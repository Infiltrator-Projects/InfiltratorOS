// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise real supervisor process creation and reaping in an isolated fixture.
// No root privileges, package-manager operations, downloads or ESP writes.
#define main native_orchestrator_entrypoint
#include "../packaging/native-orchestrator.cpp"
#undef main
#include <sys/stat.h>

static void check(bool condition, const char *message) {
    if (!condition) throw std::runtime_error(message);
}
int main() {
    char temporary[] = "/tmp/infiltrator-supervisor.XXXXXX";
    const char *root = mkdtemp(temporary);
    if (!root) return 1;
    const fs::path stage(root);
    try {
        fs::create_directory(stage / "status");
        bool rejected = false;
        try { (void)output_of({"/usr/bin/head", "-c", "2000000", "/dev/zero"}); }
        catch (const std::runtime_error &) { rejected = true; }
        int child_status = 0;
        errno = 0;
        check(rejected && waitpid(-1, &child_status, WNOHANG) == -1 && errno == ECHILD,
              "Oversized provider output must fail and reap its child");
        const auto worker = stage / "native-component-worker";
        auto script = [&](const std::string &body) {
            write_text(worker, "#!/bin/sh\nset -eu\ncd \"$(dirname \"$0\")\"\n"
                       "finish() { printf 'state=%s\\nprogress=100\\nstage=Done\\ndetail=\\n' \"$2\" "
                       "> \"status/$1-install.status\"; }\n" + body + "\n");
            if (chmod(worker.c_str(), 0700) != 0)
                throw std::runtime_error("Cannot make fixture worker executable");
        };
        for (const auto *invalid : {"", "files", "boot\\nboot", "boot\\n../files",
                                    "boot\\nunknown", "boot\\nfiles\\nfiles"}) {
            script(std::string("test \"$1\" = --plan && printf '") + invalid + "\\n'");
            rejected = false;
            try { (void)dispatch_components(stage); }
            catch (const std::runtime_error &) { rejected = true; }
            check(rejected && !fs::exists(stage / "selected.list"), "Reject invalid plans before BOOT");
        }
        const Strings batch{"system-monitor", "calculator", "calendar", "files",
                            "defragmenter", "image-viewer", "intuition", "gadtools", "asl", "graphics",
                            "expansion", "filesystem", "dos", "filesystem-fat12", "clock-binary",
                            "image-jpeg", "video-mpeg", "audio-mp3", "archive-zip", "document-pdf"};
        const std::string fixture = R"SH(
case "$*" in
  --plan) printf '%s\n' system-monitor calculator calendar files defragmenter image-viewer intuition gadtools asl graphics expansion filesystem dos boot filesystem-fat12 clock-binary image-jpeg video-mpeg audio-mp3 archive-zip document-pdf ;;
  '--component boot') finish boot complete ;;
  --queue)
    grep -qx 'state=complete' status/boot-install.status
    grep -qx 'components' phase
    while read -r job; do
        [ "$job" = boot ] || finish "$job" complete
    done < selected.list ;;
  *) exit 3 ;;
esac
)SH";
        script(fixture);
        check(dispatch_components(stage) == 0, "BOOT before a successful mixed queue");
        for (const auto &slug : batch)
            check(job_state(stage, slug) == "complete", "Missing queue member");
        check(job_state(stage, "boot") == "complete" &&
              output_of({"/bin/cat", (stage / "phase").string()}) == "verifying\n",
              "Verification follows a reaped queue");
        script(fixture + "if [ \"$1\" = --queue ]; then exit 3; fi");
        check(dispatch_components(stage) == 2 && job_state(stage, batch.front()) == "failed",
              "False success after nonzero exit must fail");
        script(R"SH(
case "$*" in
  --plan) printf '%s\n' boot filesystem-fat12 ;;
  '--component boot') exit 9 ;;
  --queue) grep -qx state=failed status/boot-install.status && finish filesystem-fat12 complete ;;
  *) exit 3 ;;
esac
)SH");
        check(dispatch_components(stage) == 2 && job_state(stage, "boot") == "failed" &&
              job_state(stage, "filesystem-fat12") == "complete",
              "BOOT failure retained without blocking independent work");
        script("case \"$*\" in --plan) echo boot ;; '--component boot') finish boot complete ;; *) exit 9 ;; esac");
        check(dispatch_components(stage) == 0, "BOOT alone needs no queue");
        script("kill -KILL $$");
        launch(stage, {"filesystem-ntfs"}, false);
        check(job_state(stage, "filesystem-ntfs") == "failed", "Killed worker marked failed");
        script("finish filesystem-fat12 complete\nexit 2");
        launch(stage, {"filesystem-fat12", "filesystem-ntfs"}, false);
        check(job_state(stage, "filesystem-fat12") == "complete" &&
              job_state(stage, "filesystem-ntfs") == "failed", "Keep successful peers after partial failure");
        script("exit 0");
        launch(stage, {"filesystem-fat12", "filesystem-ntfs"}, false);
        check(job_state(stage, "filesystem-fat12") == "failed" &&
              job_state(stage, "filesystem-ntfs") == "failed", "Missing statuses must fail");

        write_text(stage / "status/filesystem-fat12-install.status",
                   "state=complete\nprogress=0\nstage=Fake\ndetail=\n");
        check(job_state(stage, "filesystem-fat12") != "complete",
              "Supervisor rejects contradictory complete status");
        write_text(stage / "status/filesystem-fat12-install.status", "state=complete\n");
        check(job_state(stage, "filesystem-fat12") != "complete",
              "Supervisor rejects truncated complete status");
        fs::remove_all(stage);
        std::cout << "Native worker supervision contracts passed\n";
        return 0;
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
        std::error_code ignored;
        fs::remove_all(stage, ignored);
        return 1;
    }
}
