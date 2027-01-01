// SPDX-License-Identifier: GPL-3.0-or-later
// InfiltratorOS owns orchestration, not independent component builds.
// The native dispatcher validates the local component selection and launches
// independently owned native installers.
#include <algorithm>
#include <cerrno>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <set>
#include <stdexcept>
#include <string>
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>
#include "native-build-queue.h"
#include "installer-status.h"
#include "native-progress-count.h"

namespace fs = std::filesystem;
using Strings = std::vector<std::string>;
static const fs::path STATUS_ROOT("/System/Installation");

static void write_text(const fs::path &path, const std::string &value) {
    std::ofstream output(path, std::ios::binary | std::ios::trunc);
    if (!output || !(output << value)) throw std::runtime_error("Cannot write " + path.string());
}
static Strings lines(const std::string &content) {
    Strings result;
    std::string line;
    for (char c : content) {
        if (c == '\n') {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            if (!line.empty()) result.push_back(line);
            line.clear();
        } else line.push_back(c);
    }
    if (!line.empty()) result.push_back(line);
    return result;
}
static std::string joined(const Strings &items) {
    std::string result;
    for (const auto &s : items) result += s + "\n";
    return result;
}
static int run(const Strings &args, const fs::path &out) {
    if (args.empty()) throw std::runtime_error("Empty command");
    pid_t child = fork();
    if (child < 0) throw std::runtime_error("fork failed");
    if (child == 0) {
        if (!out.empty()) {
            int fd = open(out.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
            if (fd < 0) _exit(126);
            if (dup2(fd, STDOUT_FILENO) < 0) _exit(126);
            if (dup2(fd, STDERR_FILENO) < 0) _exit(126);
            close(fd);
        }
        std::vector<char *> argv;
        for (const auto &arg : args) argv.push_back(const_cast<char *>(arg.c_str()));
        argv.push_back(nullptr);
        execvp(argv.front(), argv.data());
        _exit(127);
    }
    int status = 0;
    while (waitpid(child, &status, 0) < 0) {
        if (errno != EINTR) throw std::runtime_error("waitpid failed");
    }
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    return 128 + (WIFSIGNALED(status) ? WTERMSIG(status) : 0);
}
static std::string output_of(const Strings &args) {
    int descriptors[2];
    if (pipe(descriptors) != 0) throw std::runtime_error("pipe failed");
    pid_t child = fork();
    if (child < 0) {
        close(descriptors[0]); close(descriptors[1]);
        throw std::runtime_error("fork failed");
    }
    if (child == 0) {
        close(descriptors[0]);
        if (dup2(descriptors[1], STDOUT_FILENO) < 0) _exit(126);
        close(descriptors[1]);
        std::vector<char *> argv;
        for (const auto &item : args) argv.push_back(const_cast<char *>(item.c_str()));
        argv.push_back(nullptr);
        execvp(argv.front(), argv.data());
        _exit(127);
    }
    close(descriptors[1]);
    std::string result;
    char buffer[4096];
    const char *error = nullptr;
    for (;;) {
        const ssize_t n = read(descriptors[0], buffer, sizeof(buffer));
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) { error = "Provider list read failed"; break; }
        if (n == 0) break;
        if (result.size() + static_cast<size_t>(n) > 1024 * 1024) {
            error = "Provider list exceeded 1 MiB"; break;
        }
        try { result.append(buffer, static_cast<size_t>(n)); }
        catch (...) { error = "Cannot retain provider list"; break; }
    }
    close(descriptors[0]);
    if (error) (void)kill(child, SIGKILL);
    int status = 0;
    pid_t waited;
    do { waited = waitpid(child, &status, 0); } while (waited < 0 && errno == EINTR);
    if (waited != child) throw std::runtime_error("Provider enumeration wait failed");
    if (error) throw std::runtime_error(error);
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0)
        throw std::runtime_error("Provider enumeration failed: " + args.front());
    return result;
}
// The dispatcher runs outside the Debian transaction and owns each worker
// until waitpid returns. A process exit is authoritative; an orphaned status
// file is not. One queue process owns all selected non-BOOT jobs.
static std::string job_state(const fs::path &stage, const std::string &slug) {
    InstallerStatus status{};
    const auto path = stage / "status" / (slug + "-install.status");
    if (!installer_status_read(path.c_str(), &status)) return {};
    return status.state;
}
static void failed_job(const fs::path &stage, const std::string &slug,
                       const std::string &reason) {
    const auto target = stage / "status" / (slug + "-install.status");
    const auto temporary = target.string() + ".supervisor";
    write_text(temporary, "state=failed\nprogress=100\nstage=Native worker failed\ndetail=" +
                           reason + "\n");
    fs::rename(temporary, target);
}
static void launch(const fs::path &stage, const Strings &affected, bool boot) {
    const std::string name = boot ? "boot" : "queue";
    Strings arguments{"/usr/bin/timeout", "--signal=TERM", "--kill-after=30s",
                      "86300s", (stage / "native-component-worker").string(),
                      boot ? "--component" : "--queue"};
    if (boot) arguments.emplace_back("boot");
    for (const auto &job : affected) {
        const auto status = stage / "status" / (job + "-install.status");
        write_text(status, "state=queued\nprogress=0\nstage=Queued for native installation\ndetail=Waiting for supervised worker\n");
    }
    std::cout << "Installing " << name << std::endl;
    int result = run(arguments, stage / "status" / (name + "-install.log"));
    bool reported_failure = false;
    for (const auto &job : affected) {
        const auto state = job_state(stage, job);
        if (state == "failed") reported_failure = true;
        else if (state != "complete") {
            failed_job(stage, job, "Worker exited without a terminal status (exit " + std::to_string(result) + ")");
            reported_failure = true;
        }
    }
    // A nonzero group result is expected if one member failed. If every
    // member claimed success but the process failed, fail closed on its leader.
    if (result != 0 && !reported_failure)
        failed_job(stage, affected.front(), "Worker exited unsuccessfully (exit " + std::to_string(result) + ")");
}
// BOOT owns the one clean ESP deployment. Run it after component selection
// and before the component queue, not after any provider could stage an EFI
// module. Ordinary hosted providers remain independently installable even
// when BOOT fails; future firmware publication must require BOOT success.
static void phase(const fs::path &stage, const std::string &name) {
    const auto temporary = stage / ".phase.dispatcher";
    write_text(temporary, name + "\n");
    fs::rename(temporary, stage / "phase");
}

static int dispatch_components(const fs::path &stage) {
    const auto selected = lines(output_of({(stage / "native-component-worker").string(), "--plan"}));
    Strings queue;
    std::set<std::string> seen;
    for (const auto &slug : selected) {
        if (!seen.insert(slug).second || slug.size() >= NATIVE_PROGRESS_SLUG_MAX ||
            slug.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789-") != std::string::npos)
            throw std::runtime_error("Invalid or duplicate component in installation plan");
        if (slug == "boot") continue;
        if (!infiltrator_native::queue_candidate(slug))
            throw std::runtime_error("Unexpected native job: " + slug);
        queue.push_back(slug);
    }
    if (!seen.count("boot")) throw std::runtime_error("Missing BOOT in installation plan");
    const auto manifest = stage / ".selected.list.tmp";
    write_text(manifest, joined(selected));
    fs::rename(manifest, stage / "selected.list");
    launch(stage, {"boot"}, true);
    if (!queue.empty()) {
        phase(stage, "components");
        launch(stage, queue, false);
    }
    phase(stage, "verifying");
    // Only a fully reaped, verified set may return success. Exit 2 preserves
    // diagnostics for a completed run with failed or missing component records.
    std::ifstream check(stage / "selected.list", std::ios::binary);
    for (const auto &slug : selected) {
        std::string entry;
        if (!std::getline(check, entry) || entry != slug) return 2;
    }
    if (check.peek() != EOF || check.bad()) return 2;
    return std::string_view(native_progress_run_status((stage / "status").c_str())) == "complete" ? 0 : 2;
}

static int dispatch(const fs::path &stage) {
    const fs::path canonical = fs::canonical(stage);
    if (canonical.parent_path() != STATUS_ROOT / "Work" ||
        canonical.filename().string().rfind("native-worker.", 0) != 0 ||
        !fs::is_directory(canonical / "status"))
        throw std::runtime_error("Invalid native installation stage");

    if (setenv("INFILTRATOROS_INSTALL_RUNTIME", canonical.c_str(), 1) != 0)
        throw std::runtime_error("Cannot set native installation stage");
    return dispatch_components(canonical);
}
int main(int argc, char **argv) {
    try {
        if (argc != 2) throw std::runtime_error("Usage: orchestrate-native-install STAGE");
        return dispatch(argv[1]);
    } catch (const std::exception &error) {
        std::cerr << "InfiltratorOS dispatcher: " << error.what() << "\n";
        return 1;
    }
}
