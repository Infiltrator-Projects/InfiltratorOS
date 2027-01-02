// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the production native C++ installation worker without downloading
// or invoking independent component builds. All tests are non-destructive.
#define INFILTRATOROS_NATIVE_WORKER_TEST 1
#include "../packaging/native-component-worker.cpp"
#include "../packaging/native-build-resources.h"
#include "../packaging/native-build-queue.h"
#include <algorithm>
#include <functional>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string_view>
#include <sys/wait.h>

using namespace infiltrator_native::worker;

static void check(bool condition, const char *message) {
    if (!condition) throw std::runtime_error(std::string("Native worker contract: ") + message);
}
static void rejects(const std::function<void()> &action, const char *description) {
    try {
        action();
    } catch (const std::exception &) {
        return;
    }
    throw std::runtime_error(std::string("Native worker accepted invalid ") + description);
}
static void check_build_resources() {
    using namespace infiltrator_native;
    std::vector<int> cpus;
    // Admission is limited by resources and pending work, not by the old
    // 16-job pilot. Include high-capacity machines and sparse CPU masks.
    for (int cpu = 0; cpu < 64; ++cpu) cpus.push_back(cpu * 2);
    const BuildResources roomy{cpus, cpus.size(), 128 * 1024, false, 128 * 1024};
    std::vector<BuildReservation> active;
    std::set<int> assigned;
    for (std::size_t i = 0; i < cpus.size(); ++i) {
        const auto kind = i == 1 ? BuildKind::files :
            i == 2 ? BuildKind::exfat : BuildKind::module;
        auto job = reserve_build(roomy, active, kind, cpus.size() - i);
        check(job.has_value(), "resource-rich machine can admit 64 simultaneous jobs");
        check(job->cpus.size() == 1 && assigned.insert(job->cpus.front()).second,
              "concurrent jobs get distinct CPUs from the allowed affinity mask");
        active.push_back(*job);
    }
    check(active.size() == 64, "no artificial 16-build cap");
    check(!reserve_build(roomy, active, BuildKind::module, 1), "CPU slots are not oversubscribed");
    active.pop_back();
    check(reserve_build(roomy, active, BuildKind::module, 1).has_value(),
          "a finished build frees its CPU and memory reservation");
    const BuildResources ram_limited{cpus, cpus.size(), 24 * 768, false, 24 * 768};
    active.clear();
    for (int i = 0; i < 24; ++i) {
        auto job = reserve_build(ram_limited, active, BuildKind::module, 64 - i);
        check(job.has_value(), "RAM permits 24 jobs despite former ceiling");
        active.push_back(*job);
    }
    check(!reserve_build(ram_limited, active, BuildKind::module, 1),
          "RAM limits further admissions even when CPU capacity remains");
    check(!allowed_build_cpus().empty(), "actual Linux CPU affinity is discoverable");

    TempDir fixture(fs::temp_directory_path(), "native-resources-");
    const auto proc = fixture.path;
    const auto groups = fixture.path / "cgroup";
    fs::create_directories(groups / "parent" / "worker");
    save(proc / "meminfo", "MemTotal: 33554432 kB\nMemAvailable: 25165824 kB\n");
    save(proc / "membership", "0::/parent/worker\n");
    save(groups / "parent" / "cpu.max", "400000 100000\n");
    save(groups / "parent" / "worker" / "cpu.max", "max 100000\n");
    save(groups / "parent" / "memory.max", "4294967296\n");
    save(groups / "parent" / "memory.current", "1073741824\n");
    auto sampled = build_resources(cpus, proc / "meminfo", proc / "membership", groups, proc / "io");
    save(proc / "io", "some avg10=30.00 avg60=10.00 avg300=5.00 total=1\n");
    check(io_pressure_high(proc / "io"), "I/O pressure threshold is detected");
    auto congested = build_resources(cpus, proc / "meminfo", proc / "membership", groups, proc / "io");
    check(!reserve_build(congested, {}, BuildKind::module, 2),
          "I/O pressure pauses admission even with no active build");
    check(sampled.cpu_budget == 4 && sampled.memory_mib == 2560,
          "parent cgroup quota and memory headroom limit host resources");
    auto files = reserve_build(sampled, {}, BuildKind::files, 1);
    check(files.has_value() && !reserve_build(BuildResources{cpus, 4, 0}, {*files}, BuildKind::module, 1),
          "the heavier Files build consumes more of the available RAM");

    save(groups / "parent" / "memory.current", "3758096384\n");
    sampled = build_resources(cpus, proc / "meminfo", proc / "membership", groups, proc / "absent-io");
    check(!reserve_build(sampled, {}, BuildKind::module, 2),
          "live memory starvation cannot be bypassed by a serial start");
    auto busy = roomy;
    busy.idle_cpus = std::vector<int>{2, 6};
    auto job = reserve_build(busy, {}, BuildKind::module, 1);
    check(job && job->cpus == std::vector<int>({2, 6}), "last build can use spare idle CPUs");
    busy.disk_mib = 0;
    check(!reserve_build(busy, {}, BuildKind::module, 1), "disk exhaustion blocks admission");
    busy.disk_mib = 1024;
    busy.disk_capacity_mib = 512;
    busy.idle_cpus.reset();
    check(job && !reserve_build(busy, {*job}, BuildKind::module, 1), "disk reservations enforced");
    const CpuTicks before{{0, {100, 10}}, {2, {100, 50}}};
    const CpuTicks after{{0, {200, 15}}, {2, {200, 100}}};
    auto idle = idle_build_cpus({0, 2}, before, after);
    check(idle && *idle == std::vector<int>{2}, "interval CPU load filters busy CPUs");
}
static int rollback_fixture(const fs::path &base) {
    // Only run against an intentionally disposable CI host, with a unique
    // synthetic package that cannot conflict with an Infiltrator application.
    const std::string name = "infiltratoros-ci-rollback-fixture";
    const std::string path = "/usr/share/" + name + "/value";
    if (geteuid() != 0 || !pkg_query(name, "${Status}").empty()) return 1;
    TempDir fixture(base, "native-rollback-test-");
    auto package = [&](const std::string &version, const std::string &content) {
        const auto root = fixture.path / ("tree-" + version);
        fs::create_directories(root / "DEBIAN");
        const auto file = root / fs::path(path).relative_path();
        fs::create_directories(file.parent_path());
        save(file, content);
        save(root / "DEBIAN/control", "Package: " + name + "\nVersion: " + version +
            "\nArchitecture: amd64\nMaintainer: Test <test@example.invalid>\nDescription: rollback fixture\n");
        const auto deb = fixture.path / (name + "_" + version + "_amd64.deb");
        required({"/usr/bin/dpkg-deb", "--build", "--root-owner-group", root.string(), deb.string()});
        return deb;
    };
    int result = 1;
    try {
        const auto old = package("1.0.1", "previous\n");
        required({"/usr/bin/dpkg", "-i", old.string()});
        fs::rename(old, fixture.path / "previous.deb");
        const auto next = package("1.0.1", "replacement\n");
        apply_native_version(next, "1.0.1");
        Entry entry{"fixture", "fixture", "InfiltratorOS-CI-Rollback-Fixture", name, path, "application"};
        bool restored = false, upgraded = false;
        try {
            replace_deb_with_recovery(entry, next, fixture.path, [&] {
                check(pkg_query(name, "${Version}") == "1.0.1+native1", "same-release native upgrade");
                check(read_file(path) == "replacement\n", "replacement installed before injected verification failure");
                upgraded = true;
                throw std::runtime_error("injected post-install verification failure");
            });
        } catch (const std::exception &error) {
            restored = std::string(error.what()).find("previous package restored and verified") != std::string::npos;
            if (!upgraded || !restored) std::cerr << error.what() << '\n';
        }
        check(upgraded && restored && pkg_query(name, "${Version}") == "1.0.1" &&
              read_file(path) == "previous\n", "failed replacement restores actual previous Debian package");
        std::cout << "Native Debian package rollback fixture passed\n";
        result = 0;
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
    }
    if (execute({"/usr/bin/dpkg", "--purge", name}) != 0) result = 1;
    return result;
}
int main(int argc, char **argv) {
    if (argc == 3 && std::string_view(argv[1]) == "--rollback-fixture")
        return rollback_fixture(argv[2]);
    if (argc > 1)
        return native_component_worker_entrypoint(argc, argv);
    try {
        check_build_resources();
        {
            TempDir database(fs::temp_directory_path(), "dpkg-reference-");
            save(database.path / "status",
                 "Package: reference-fixture\nStatus: install ok installed\nArchitecture: amd64\n"
                 "Version: 1.0\nBreaks: clock-unix (<< 1.1)\n"
                 "Description: fixture\nMaintainer: Test <test@example.org>\n\n");
            const auto ref = output({"/usr/bin/dpkg-query", "--admindir=" + database.path.string(),
                                     "-W", "-f=${Status}\t${Version}\t${Architecture}", "clock-unix"});
            check(ref == "unknown ok not-installed" && no_previous_package(tabs(ref)),
                  "dpkg reference-only entries have no rollback payload");
            for (const auto *state : {"install ok installed", "install ok unpacked",
                                      "install reinstreq half-installed", "install ok half-configured",
                                      "unknown ok not-installed"})
                check(!no_previous_package(tabs(std::string(state) + "\t1.0\tamd64")),
                      "previous or inconsistent packages must still pass recovery checks");
        }
        for (const auto &contract : infiltrator_native::application_contracts) {
            const auto entry = application(std::string(contract.slug));
            check(entry.slug() == contract.slug && entry.repo == contract.repository &&
                  entry.package == contract.package && entry.resource == contract.resource &&
                  infiltrator_native::queue_candidate(entry.slug()) == contract.queued,
                  "one application registry drives package and queue identities");
        }
        {
            TempDir temp(fs::temp_directory_path(), "native-status-bounds-");
            Status status(temp.path, "test");
            status.write("failed", 100, std::string(500, 's'), std::string(5000, 'd'));
            const auto record = read_file(status.path);
            check(record.find("stage=" + std::string(252, 's') + "...\n") != std::string::npos &&
                  record.find("detail=" + std::string(1020, 'd') + "...\n") != std::string::npos,
                  "oversized status diagnostics remain valid and bounded");
        }
        {
            std::string capture;
            check(execute({"/bin/sh", "-c", "printf verified"}, &capture) == 0 &&
                  capture == "verified", "Subprocess capture retains output");
            // Simulate an unrelated parallel download with a writable
            // descriptor open when the native worker launches a child.
            TempDir fixture(fs::temp_directory_path(), "native-fd-");
            const auto run = fixture.path / "pending.run";
            int fd = open(run.c_str(), O_WRONLY | O_CREAT | O_TRUNC, 0700);
            check(fd >= 3, "Writable installer descriptor fixture");
            const int result = execute({"/bin/sh", "-c",
                "test ! -e /proc/self/fd/$1", "fd-check", std::to_string(fd)});
            close(fd);
            check(result == 0, "Native child cannot inherit another installer's writable descriptor");
            const auto log = fixture.path / "exec.log";
            check(execute({"/nonexistent/infiltrator-native-command"}, nullptr, log) == 127 &&
                  read_file(log).find("Cannot execute native command") != std::string::npos,
                  "Failed exec records a diagnostic");
            rejects([&]() {
                std::string large;
                (void)execute({"/usr/bin/head", "-c", "5000000", "/dev/zero"}, &large);
            }, "Oversized subprocess capture must be rejected after reaping");
            int status = 0;
            errno = 0;
            check(waitpid(-1, &status, WNOHANG) == -1 && errno == ECHILD,
                  "Oversized capture left an unreaped child");
        }
        check(!installed_package_matches("install ok installed\t1.2.3\tamd64", "1.2.3"),
              "Current generic release still needs its independent native RUN");
        check(installed_package_matches("install ok installed\t1.2.3+native1\tamd64", "1.2.3"),
              "Current native release is skipped");
        check(installed_package_matches("install ok installed\t1.2.3+nativepgo12\tamd64", "1.2.3"),
              "Current PGO release is skipped");
        check(!installed_package_matches("install ok installed\t1.2.30+native1\tamd64", "1.2.3") &&
              !installed_package_matches("install ok installed\t1.2.2+native1\tamd64", "1.2.3") &&
              !installed_package_matches("install ok installed\t1.2.3+native1+native1\tamd64", "1.2.3") &&
              !installed_package_matches("install ok installed\t1.2.3+nativepgo0\tamd64", "1.2.3") &&
              !installed_package_matches("install ok unpacked\t1.2.3+native1\tamd64", "1.2.3") &&
              !installed_package_matches("install ok installed\t1.2.3+native1\tarm64", "1.2.3") &&
              !installed_package_matches("install ok installed\t1.2.3", "1.2.3") &&
              !installed_package_matches("", "1.2.3"),
              "Different, incomplete, wrong-architecture and absent packages are not skipped");
        check(exact_installed_identity("install ok installed\t1.2.3+native1\tamd64", "1.2.3+native1"),
              "Installed package matches exact built version and architecture");
        check(!exact_installed_identity("install ok installed\t1.2.3\tamd64", "1.2.3+native1") &&
              !exact_installed_identity("install ok installed\t1.2.3+native1\tarm64", "1.2.3+native1") &&
              !exact_installed_identity("install ok unpacked\t1.2.3+native1\tamd64", "1.2.3+native1") &&
              !exact_installed_identity("", ""),
              "Wrong version, architecture and incomplete installation fail verification");
        const std::string sbat = "sbat,1,SBAT Version,sbat,1,https://github.com/rhboot/shim/blob/main/SBAT.md\n"
            "boot,1,Infiltrator-Projects,boot,0.1.697,https://github.com/Infiltrator-Projects/Boot\n";
        check(boot_release_matches(sbat, "0.1.697") &&
              !boot_release_matches(sbat, "0.1.69") &&
              !boot_release_matches(sbat, "0.1.698"), "BOOT's own SBAT release identity");
        const std::string fat_mount = "13 1 8:1 / /boot/efi rw shared:4 - vfat /dev/sda1 rw\n";
        std::istringstream esp(fat_mount), parent_only(fat_mount), stacked(fat_mount + fat_mount),
            wrong_fs("13 1 8:1 / /boot/efi rw - ext4 /dev/sda1 rw\n"),
            truncated("13 1 8:1 / /boot/efi rw - vfat\n");
        check(efi_mounted(esp, "/boot/efi") && !efi_mounted(parent_only, "/boot") &&
              !efi_mounted(stacked, "/boot/efi") && !efi_mounted(wrong_fs, "/boot/efi") &&
              !efi_mounted(truncated, "/boot/efi"), "Exact unambiguous EFI mount");
        const auto defrag_deps = application_build_dependencies(application("defragmenter"));
        check(std::find(defrag_deps.begin(), defrag_deps.end(), "util-linux") == defrag_deps.end(),
              "Defragmenter must not request util-linux");
        const auto calendar_deps = build_dependency_packages(application("calendar"));
        check(std::find(calendar_deps.begin(), calendar_deps.end(), "libicu-dev") == calendar_deps.end(),
              "Calendar application must build without ICU");
        check(std::find(calendar_deps.begin(), calendar_deps.end(), "libgtk-3-dev") == calendar_deps.end(),
              "Calendar must use the desktop GTK runtime without its development dependencies");
        for (const auto *runner : {"nodejs", "gjs"})
            check(std::find(calendar_deps.begin(), calendar_deps.end(), runner) == calendar_deps.end(),
                  "Calendar must leave test engines out of native installation");
        auto temporal = catalogue("packaging/temporal-resources.json", 54);
        auto established = catalogue("packaging/filesystem-resources.json", 5);
        auto additional = catalogue("packaging/filesystem-additional.json", 43);
        auto datatypes = catalogue("packaging/datatype-resources.json", 25);
        check(temporal.size() == 54, "temporal cardinality");
        const std::set<std::string> provider_prerequisites{
            "build-essential", "binutils", "dpkg-dev", "pkg-config", "gettext", "git",
            "libglib2.0-dev", "cmake", "libssl-dev", "libsqlite3-dev",
            "exfatprogs", "dosfstools", "genisoimage", "xfsprogs",
            "e2fsprogs", "autoconf", "automake", "libtool", "libgcrypt20-dev"};
        for (const auto *group : {&temporal, &established, &additional, &datatypes}) {
            for (const auto &entry : *group) {
                check(entry.package == entry.slug(), "package identity matches the native component");
                const auto deps = build_dependency_packages(entry);
                if (entry.id == "xfs4" || entry.id == "xfs")
                    check(std::find(deps.begin(), deps.end(), "xfsprogs") != deps.end(),
                          "Both XFS native builds require xfsprogs");
                check(std::find(deps.begin(), deps.end(), "util-linux") == deps.end(),
                      "Providers must not request util-linux");
                if (entry.id == "btrfs")
                    check(std::set<std::string>(deps.begin(), deps.end()) ==
                          std::set<std::string>{"build-essential", "binutils", "dpkg-dev",
                                                "cmake", "git", "pkg-config"},
                          "Standalone Btrfs needs only its toolchain");
                for (const auto &dep : deps)
                    check(provider_prerequisites.count(dep) == 1, "Unexpected provider prerequisite");
                if (entry.kind == "calendar" || entry.kind == "clock") {
                    check(std::find(deps.begin(), deps.end(), "ghostscript") == deps.end(),
                          "provider builds use the released guide");
                    check(std::find(deps.begin(), deps.end(), "libicu-dev") == deps.end(),
                          "Calendar and clock providers must build without ICU");
                    check(std::find(deps.begin(), deps.end(), "libglib2.0-dev") != deps.end(),
                          "Calendar and clock providers retain GLib");
                }
            }
        }
        for (const auto &entry : datatypes) {
            const auto slug = entry.slug();
            check(entry.kind == "datatype" && infiltrator_native::queue_candidate(slug),
                  "file provider must use the native queue");
            check(entry.package == slug && fs::path(entry.resource).filename() != slug + ".so" &&
                  fs::path(entry.resource).extension() == ".so",
                  "file provider filename must be independent of its package ID");
            check(build_dependency_packages(entry) ==
                  Strings({"build-essential", "binutils", "dpkg-dev", "git"}),
                  "standalone provider toolchain");
            check(build_only_arguments(entry, "/tmp/output", "2") ==
                  Strings({"--profile", "aggressive", "--jobs", "2", "--system-package-mode",
                           "--build-only", "--output", "/tmp/output"}), "file provider installer options");
            const auto name = slug + "-0.0.2-native-installer.run";
            const auto path = "/Infiltrator-Projects/" + entry.repo + "/releases/download/v0.0.2/" + name;
            const auto page = "<a href=\"" + path + "\">RUN</a><clipboard-copy value=\"sha256:" +
                std::string(64, 'b') + "\" aria-label=\"Copy to clipboard digest for " + name + "\"></clipboard-copy>";
            const auto asset = native_asset(entry, "v0.0.2", page);
            check(asset.url == "https://github.com" + path && asset.sha == std::string(64, 'b'),
                  "file provider release name and digest");
        }
        {
            TempDir fixture(fs::temp_directory_path(), "native-datatype-");
            const auto file = fixture.path / "catalogue.json";
            auto wrong = read_file("packaging/datatype-resources.json");
            wrong.replace(wrong.find("/Images/"), 8, "/Audio/");
            save(file, wrong);
            rejects([&]() { (void)catalogue(file); }, "image assigned to audio directory");
            wrong = read_file("packaging/datatype-resources.json");
            wrong.insert(wrong.find("JPEG.so"), "wrong-");
            save(file, wrong);
            rejects([&]() { (void)catalogue(file); }, "wrong module name in the correct directory");
        }
        check(established.size() == 5, "established cardinality");
        check(additional.size() == 43, "additional cardinality");
        // Repository renames do not necessarily change published package identities.
        // Each MINIX version owns its own installer, package and module.
        struct RenamedProvider {
            const char *id, *repo, *package, *resource, *tag, *asset;
        };
        for (const auto &expected : std::vector<RenamedProvider>{
            {"ntfs", "Filesystem-NTFS", "filesystem-ntfs",
             "/System/Libraries/Filesystems/NTFS.so", "v1.0.117", "filesystem-ntfs-1.0.117-native-installer.run"},
            {"ufs1", "Filesystem-UFS1", "filesystem-ufs1",
             "/System/Libraries/Filesystems/UFS1.so", "v1.0.114", "filesystem-ufs1-1.0.114-native-installer.run"},
            {"xfs4", "Filesystem-XFS4", "filesystem-xfs4",
             "/System/Libraries/Filesystems/XFS 4.so", "v0.1.0", "filesystem-xfs4-0.1.0-native-installer.run"},
            {"swap0", "Filesystem-Swap0", "filesystem-swap0",
             "/System/Libraries/Filesystems/Swap 0.so", "v0.1.1", "filesystem-swap0-0.1.1-native-installer.run"},
            {"xfs", "Filesystem-XFS5", "filesystem-xfs",
             "/System/Libraries/Filesystems/XFS 5.so", "v1.1.0", "filesystem-xfs-1.1.0-native-installer.run"},
            {"swap", "Filesystem-Swap1", "filesystem-swap",
             "/System/Libraries/Filesystems/Swap 1.so", "v1.1.0", "filesystem-swap-1.1.0-native-installer.run"},
            {"fosfat", "Filesystem-FOS", "filesystem-fosfat",
             "/System/Libraries/Filesystems/Fosfat.so", "v0.1.0", "filesystem-fosfat-0.1.0-native-installer.run"},
            {"sysv", "Filesystem-SysV-R4", "filesystem-sysv",
             "/System/Libraries/Filesystems/SysV.so", "v1.0.0", "filesystem-sysv-1.0.0-native-installer.run"},
            {"minix1", "Filesystem-Minix1", "filesystem-minix1",
             "/System/Libraries/Filesystems/Minix 1.so", "v1.0.4", "filesystem-minix1-1.0.4-native-installer.run"},
            {"minix2", "Filesystem-Minix2", "filesystem-minix2",
             "/System/Libraries/Filesystems/Minix 2.so", "v1.0.4", "filesystem-minix2-1.0.4-native-installer.run"},
            {"minix3", "Filesystem-Minix3", "filesystem-minix3",
             "/System/Libraries/Filesystems/Minix 3.so", "v1.0.0", "filesystem-minix3-1.0.0-native-installer.run"}
        }) {
            const auto it = std::find_if(additional.begin(), additional.end(),
                [&](const Entry &entry) { return entry.id == expected.id; });
            check(it != additional.end() && it->repo == expected.repo &&
                  it->slug() == std::string("filesystem-") + expected.id &&
                  it->package == expected.package && it->resource == expected.resource,
                  "renamed repository matches its published provider identity");
            const std::string base = std::string("/Infiltrator-Projects/") + expected.repo;
            const std::string path = base + "/releases/download/" + expected.tag + "/" + expected.asset;
            const std::string page = "<a href=\"" + path + "\">RUN</a><clipboard-copy value=\"sha256:" +
                std::string(64, 'a') + "\" aria-label=\"Copy to clipboard digest for " +
                expected.asset + "\"></clipboard-copy>";
            const std::string prefix = "https://github.com" + base + "/releases/tag/";
            check(verified_redirect_tag(prefix, 302, prefix + expected.tag) == expected.tag &&
                  native_asset(*it, expected.tag, page).url == "https://github.com" + path,
                  "canonical repository redirect and exact published native RUN name");
            check(infiltrator_native::queue_candidate(it->slug()), "renamed provider remains scheduled");
        }
        {
            TempDir fixture(fs::temp_directory_path(), "native-catalogue-");
            const auto file = fixture.path / "catalogue.json";
            const std::string valid = R"([{"id":"xfs","name":"XFS","repository":"Filesystem-XFS5","package":"filesystem-xfs","resource":"/System/Libraries/Filesystems/XFS 5.so"}])";
            save(file, valid);
            check(catalogue(file, 1).front().slug() == "filesystem-xfs", "renamed provider canonical slug");
            auto invalid = valid;
            invalid.replace(invalid.find("filesystem-xfs"), std::string("filesystem-xfs").size(),
                            "filesystem-xfs5");
            save(file, invalid);
            rejects([&]() { (void)catalogue(file); }, "renamed provider wrong package identity");
            invalid = valid;
            invalid.insert(invalid.find("filesystem-xfs"), "infiltrator-");
            save(file, invalid);
            rejects([&]() { (void)catalogue(file); }, "obsolete package prefix");
            invalid = valid;
            invalid.replace(invalid.find("Filesystem-XFS5"), std::string("Filesystem-XFS5").size(),
                            "Filesystem-Unknown");
            save(file, invalid);
            rejects([&]() { (void)catalogue(file); }, "unrelated repository alias");
            invalid = valid;
            invalid.replace(invalid.find("\"id\":\"xfs\""), std::string("\"id\":\"xfs\"").size(),
                            "\"id\":\"other\"");
            save(file, invalid);
            rejects([&]() { (void)catalogue(file); }, "wrong provider id");
        }
        check(std::none_of(additional.begin(), additional.end(), [](const Entry &entry) {
            return entry.id == "minix";
        }), "obsolete combined MINIX identity is not selected");
        check(std::any_of(additional.begin(), additional.end(), [](const Entry &entry) {
            return entry.id == "bcachefs" && entry.kind != "documentation" &&
                   entry.resource == "/System/Libraries/Filesystems/bcachefs.so";
        }), "Bcachefs requires its recognition module");
        const std::set<std::string> documentation_ids{};
        std::set<std::string> observed_documentation;
        for (const auto &entry : additional) {
            if (entry.kind != "documentation") continue;
            check(entry.resource == "/System/Resources/Manuals/Filesystems/" + entry.repo + ".pdf",
                  "documentation-only provider has a PDF, not a shared-object resource");
            check(infiltrator_native::queue_candidate(entry.slug()),
                  "documentation-only component uses normal resource admission");
            const auto deps = build_dependency_packages(entry);
            check(std::find(deps.begin(), deps.end(), "build-essential") == deps.end(),
                  "documentation packaging does not require a compiler");
            observed_documentation.insert(entry.id);
        }
        check(observed_documentation == documentation_ids, "exact documentation-only inventory");
        // The two new released providers follow the same generic queue and
        // package/resource identity as all other independent filesystems.
        for (const auto *id : {"bfs", "efs"}) {
            const auto entry = std::find_if(additional.begin(), additional.end(),
                [&](const Entry &e) { return e.id == id; });
            const std::string slug = std::string("filesystem-") + id;
            const std::string name = id == std::string_view("bfs") ? "BFS" : "EFS";
            check(entry != additional.end() && entry->slug() == slug &&
                  entry->repo == "Filesystem-" + name &&
                  entry->package == slug &&
                  entry->resource == "/System/Libraries/Filesystems/" + name + ".so" &&
                  infiltrator_native::queue_candidate(slug),
                  "new filesystem uses the ordinary independent native queue");
        }
        for (const auto *id : {"cpm", "gfs2", "jfs", "f2fs"}) {
            const auto entry = std::find_if(additional.begin(), additional.end(),
                [&](const Entry &e) { return e.id == id; });
            check(entry != additional.end() && entry->kind != "documentation", "published runtime promoted");
            const std::string name = id == std::string_view("cpm") ? "CPM" : id == std::string_view("gfs2") ? "GFS2" : id == std::string_view("jfs") ? "JFS" : "F2FS";
            check(entry->resource == "/System/Libraries/Filesystems/" + name + ".so", "native runtime resource");
            const auto deps = build_dependency_packages(*entry);
            check(std::find(deps.begin(), deps.end(), "build-essential") != deps.end(), "native compilation dependencies");
        }
        for (const auto *id : {"ocfs2", "vmfs", "vmfs6"}) {
            const auto entry = std::find_if(additional.begin(), additional.end(),
                [&](const Entry &e) { return e.id == id; });
            check(entry != additional.end() && entry->kind != "documentation", "qualified runtime entry");
            const std::string name = id == std::string_view("ocfs2") ? "OCFS2" : id == std::string_view("vmfs6") ? "VMFS6" : "VMFS";
            check(entry->resource == "/System/Libraries/Filesystems/" + name + ".so", "native shared-object path");
            const auto deps = build_dependency_packages(*entry);
            check(std::find(deps.begin(), deps.end(), "build-essential") != deps.end(), "runtime build prerequisites");
        }
        const auto nilfs = std::find_if(additional.begin(), additional.end(), [](const Entry &e) { return e.id == "nilfs2"; });
        check(nilfs != additional.end() && nilfs->kind != "documentation" && nilfs->resource == "/System/Libraries/Filesystems/NILFS2.so", "published NILFS2 native runtime");
        const auto nilfs_deps = build_dependency_packages(*nilfs);
        check(std::find(nilfs_deps.begin(), nilfs_deps.end(), "build-essential") != nilfs_deps.end(), "NILFS2 native compilation dependencies");
        TempDir module_fixture(fs::temp_directory_path(), "native-module-");
        const auto source = module_fixture.path / "provider.c";
        const auto module = module_fixture.path / "provider.so";
        const auto compile_provider = [&](const char *declaration) {
            save(source, declaration);
            required({"/usr/bin/cc", "-shared", "-fPIC", "-nostdlib",
                      "-o", module.string(), source.string()});
        };
        compile_provider("void infiltrator_filesystem_api_v2(void) {}\n");
        check(exports_common_filesystem_api(module), "Common V2 function export");
        check(!validate_common_descriptor(module, "fat12"), "symbol without a valid descriptor refused");
        const auto valid_module = module_fixture.path / "valid.so";
        const auto invalid_module = module_fixture.path / "invalid.so";
        const std::string fixture_source = "src/infiltratr-common/tests/filesystem_module_v2_native_fixture.c";
        required({"/usr/bin/cc", "-shared", "-fPIC", "-Isrc/infiltratr-common/include",
                  "-o", valid_module.string(), fixture_source});
        required({"/usr/bin/cc", "-shared", "-fPIC", "-Isrc/infiltratr-common/include",
                  "-DIFS_FIXTURE_INVALID_V2", "-o", invalid_module.string(), fixture_source});
        check(validate_common_descriptor(valid_module, "fat12"), "canonical Common V2 descriptor validated");
        check(!validate_common_descriptor(valid_module, "ntfs"), "wrong native format identity rejected");
        check(!validate_common_descriptor(invalid_module, "fat12"), "invalid claimed callback group rejected");
        compile_provider("void infiltrator_filesystem_api_v1(void) {}\n");
        check(!exports_common_filesystem_api(module), "obsolete filesystem export refused");
        compile_provider("void infiltrator_filesystem_api_v2(void) {}\n"
                         "void infiltrator_filesystem_ntfs_v1(void) {}\n");
        check(!exports_common_filesystem_api(module), "mixed filesystem exports refused");
        compile_provider("void infiltrator_filesystem_ntfs_v1(void) {}\n"
                         "void infiltrator_filesystem_api_v2(void) {}\n");
        check(!exports_common_filesystem_api(module), "mixed exports refused in any order");
        compile_provider("extern void infiltrator_filesystem_ntfs_v1(void);\n"
                         "void infiltrator_filesystem_api_v2(void) { infiltrator_filesystem_ntfs_v1(); }\n");
        check(!exports_common_filesystem_api(module), "obsolete filesystem import refused");
        compile_provider("int infiltrator_filesystem_api_v2;\n");
        check(!exports_common_filesystem_api(module), "filesystem data symbol refused");
        compile_provider("extern void infiltrator_filesystem_api_v2(void);\n"
                         "void run(void) { infiltrator_filesystem_api_v2(); }\n");
        check(!exports_common_filesystem_api(module), "undefined filesystem import refused");
        for (auto slug : {"filesystem-fat12", "filesystem-fat16", "filesystem-fat32",
                          "filesystem-exfat", "filesystem-ofs", "filesystem-ntfs",
                          "filesystem-ffs", "filesystem-hfs", "files", "clock-chinese-ke",
                          "calendar-byzantine", "clock-babylonian-hours", "calendar-indian",
                          "calendar-swedish-historical", "calendar-gregorian",
                          "calendar-islamic-umalqura"})
            check(infiltrator_native::queue_candidate(slug), "smart queue membership");
        check(infiltrator_native::queue_candidate("filesystem-ext2") &&
              infiltrator_native::queue_candidate("calendar-armenian-traditional") &&
              !infiltrator_native::queue_candidate("boot"),
              "all selected provider families are eligible; BOOT is not a parallel build");
        for (const auto &id : {"intuition", "gadtools", "asl", "graphics", "expansion", "filesystem", "dos"}) {
            const auto library = application(id);
            const bool storage = library.id == "expansion" || library.id == "filesystem" || library.id == "dos";
            const std::string directory = storage ? "/System/Libraries/" : "/System/Libraries/Interface/";
            check(infiltrator_native::storage_library(id) == storage && infiltrator_native::system_library(id) &&
                  library.slug() == id && library.package == id &&
                  library.resource == directory + library.repo + ".so" &&
                  build_dependency_packages(library) == Strings({"build-essential", "binutils", "dpkg-dev", "git"}),
                  "System libraries have separate native builds");
            const auto name = library.slug() + "-0.3.0-native-installer.run";
            const auto path = "/Infiltrator-Projects/" + library.repo + "/releases/download/v0.3.0/" + name;
            const auto page = "<a href=\"" + path + "\">RUN</a><clipboard-copy value=\"sha256:" +
                std::string(64, 'a') + "\" aria-label=\"Copy to clipboard digest for " + name + "\"></clipboard-copy>";
            const auto asset = native_asset(library, "v0.3.0", page);
            check(asset.url == "https://github.com" + path && asset.sha == std::string(64, 'a'),
                  "System library native release digest and RUN filename");
        }
        const auto viewer = application("image-viewer");
        check(build_dependency_packages(viewer) == Strings({"build-essential", "binutils", "dpkg-dev", "git"}),
              "Image Viewer builds independently");
        check(infiltrator_native::queued_applications.size() == 13 &&
              viewer.repo == "Image-Viewer" && viewer.package == "image-viewer" &&
              viewer.resource == "/Programs/Image Viewer" && viewer.kind == "application" &&
              !native_datatype_folder(viewer.id.data(), viewer.id.size()),
              "Image Viewer is a separate application, not an image module");
        for (const auto app : infiltrator_native::queued_applications) {
            check(infiltrator_native::queue_candidate(app), "applications and system libraries are queued");
            const auto e = application(std::string(app));
            check(!application_build_dependencies(e).empty(), "application prerequisites declared");
            auto args = build_only_arguments(e, "/tmp/output", "2");
            if (app == "calendar")
                check(args == Strings({"--build-only", "--output-dir", "/tmp/output"}),
                      "Calendar build-only contract");
            else if (app == "calculator" || app == "system-monitor" || app == "image-viewer" || infiltrator_native::system_library(app))
                check(args == Strings({"--system-package-mode", "--jobs", "2", "--build-only", "--output", "/tmp/output"}),
                      "explicit application CPU reservation");
            else
                check(args == Strings({"--system-package-mode", "--build-only", "--output", "/tmp/output"}),
                      "application-owned build-only contract");
        }
        {
            // Execute the actual scheduler and subprocess path with
            // disposable packages; no host package installation is performed.
            TempDir fixture(fs::temp_directory_path(), "native-all-apps-");
            std::vector<Job> jobs;
            std::map<std::string, std::string> failures;
            const auto logs = fixture.path / "logs";
            fs::create_directory(logs);
            Asset asset;
            asset.version = "1.2.3";
            for (const auto slug : infiltrator_native::queued_applications) {
                const auto app = application(std::string(slug));
                const auto dir = fixture.path / app.slug();
                const auto package_tree = dir / "tree";
                fs::create_directories(package_tree / "DEBIAN");
                const auto version = app.id == "calendar" ? "1.2.3+nativepgo1" :
                    app.id == "files" || app.id == "defragmenter" || app.id == "image-viewer" ||
                    infiltrator_native::system_library(app.id) ? "1.2.3+native1" : "1.2.3";
                save(package_tree / "DEBIAN/control", "Package: " + app.package +
                     "\nVersion: " + version + "\nArchitecture: amd64\n"
                     "Maintainer: Test <test@example.invalid>\nDescription: disposable scheduler fixture\n");
                save(package_tree / "payload", app.id + "\n");
                save(package_tree / "DEBIAN/postinst", "#!/bin/sh\nexit 0\n");
                check(chmod((package_tree / "DEBIAN/postinst").c_str(), 0755) == 0, "fixture script mode");
                required({"/usr/bin/dpkg-deb", "--build", "--root-owner-group",
                          package_tree.string(), (dir / "input.deb").string()});
                auto run = dir / "native.run";
                // The private output folder is the final option in each
                // supported contract. Check the actual CPU count as seen by
                // the released getconf-based Calendar/Defragmenter scripts.
                save(run, "#!/bin/sh\nset -eu\nout=''\n"
                     "while [ \"$#\" -gt 0 ]; do\n"
                     " case \"$1\" in --output|--output-dir) shift; out=$1;; esac\n shift\n done\n"
                     "[ -n \"$out\" ]\n"
                     "if [ -x \"$out/scheduler-bin/getconf\" ]; then\n"
                     " [ \"$(getconf _NPROCESSORS_ONLN)\" = \"$(printf '%s' \"$MAKEFLAGS\" | cut -c3-)\" ]\n"
                     "fi\n"
                     "cp \"$(dirname \"$0\")/input.deb\" \"$out/result.deb\"\n");
                if (chmod(run.c_str(), 0700) != 0)
                    throw std::runtime_error("Cannot make fixture RUN executable");
                const auto folder = dir / "output";
                fs::create_directory(folder);
                jobs.push_back({app, {}, run, folder, {}, true});
            }
            // Inject only the network lookup. Discovery must run before
            // compiler admission, while other independent jobs may build.
            build_packages(jobs, logs, failures, [&](const Entry &entry) {
                const auto status = read_file(logs / (entry.slug() + "-install.status"));
                check(status.find("stage=Resolving independent installer\n") != std::string::npos,
                      "lookup runs in the independent discovery lane");
                check(read_file(logs / "smart-build-timings.log").find("started " + entry.slug() + ";") == std::string::npos,
                      "scheduler does not reserve compiler resources before lookup");
                return asset;
            });
            check(failures.empty(), "independent application and library builds succeed");
            // A reverse-order selection must be safe even when DOS resolves
            // first. Never report an already-current DOS as healthy if its
            // missing registry cannot be restored.
            for (const auto mode : {0, 1, 2}) {
                std::vector<Job> storage;
                for (const auto id : {"dos", "expansion", "filesystem"}) {
                    const auto dir = fixture.path / id;
                    auto out = dir / ("ordered-" + std::to_string(mode));
                    fs::create_directory(out);
                    storage.push_back({application(id), {}, dir / "native.run", out, {}, true});
                }
                Strings installed;
                std::map<std::string, std::string> errors;
                build_packages(storage, logs, errors, [&](const Entry &entry) {
                    auto result = asset;
                    result.current = (mode == 1 && entry.id == "filesystem") ||
                                     (mode == 2 && entry.id == "dos");
                    return result;
                }, [&](Job &job) {
                    if (mode == 2 && job.entry.id == "filesystem")
                        throw std::runtime_error("Registry installation failed");
                    installed.push_back(job.entry.id);
                });
                const auto registry = std::find(installed.begin(), installed.end(), "filesystem");
                const auto dos = std::find(installed.begin(), installed.end(), "dos");
                check(std::find(installed.begin(), installed.end(), "expansion") != installed.end(),
                      "Expansion remains independent of the registry");
                if (mode == 2) {
                    check(errors.count("filesystem") && errors.count("dos") && dos == installed.end() &&
                          read_file(logs / "dos-install.status").find("state=failed") != std::string::npos,
                          "Failed registry prevents a false DOS success");
                } else {
                    check(errors.empty() && dos != installed.end() &&
                          (mode == 1 ? registry == installed.end() : registry < dos),
                          "DOS waits for an installed or verified registry");
                }
            }
            // A current result must bypass both RUN execution and installation.
            const auto skipdir = fixture.path / "already-current";
            fs::create_directory(skipdir);
            std::vector<Job> current_jobs{{application("calculator"), {}, skipdir / "missing.run", skipdir, {}, true}};
            bool installation_called = false;
            build_packages(current_jobs, logs, failures, [](const Entry &) {
                return Asset{"1.2.3", "", "", 0, true};
            }, [&](Job &) { installation_called = true; }, {}, [] {
                throw std::runtime_error("Current component must not sample compilation resources");
                return infiltrator_native::BuildResources{};
            });
            check(failures.empty() && !installation_called &&
                  read_file(logs / "calculator-install.status").find("state=complete\n") != std::string::npos &&
                  read_file(logs / "smart-build-timings.log").find("skipped calculator") != std::string::npos,
                  "Current component completes without running a missing installer");
            for (const auto &job : jobs) {
                check(regular(job.package), "scheduler returns verified real Debian package");
                const auto input = (job.folder.parent_path() / "input.deb").string();
                const auto expected = job.entry.id == "calendar" ? "1.2.3+nativepgo1" : "1.2.3+native1";
                check(output({"/usr/bin/dpkg-deb", "-f", job.package.string(), "Version"}) == expected,
                      "native version after running independent installer");
                const auto data = lines(output({"/usr/bin/ar", "t", input})).at(2);
                std::string before, after;
                check(execute({"/usr/bin/ar", "p", input, data}, &before) == 0 && !before.empty() &&
                      execute({"/usr/bin/ar", "p", job.package.string(), data}, &after) == 0 && before == after,
                      "compressed native payload is byte-identical");
                const auto control = job.folder / "metadata";
                required({"/usr/bin/dpkg-deb", "--control", job.package.string(), control.string()});
                check(read_file(control / "postinst") == "#!/bin/sh\nexit 0\n" &&
                      access((control / "postinst").c_str(), X_OK) == 0, "maintainer script and mode preserved");
                const auto hash = digest(job.package);
                if (job.entry.id != "system-monitor" && job.entry.id != "calculator")
                    check(hash == digest(input), "existing native DEB left intact");
                apply_native_version(job.package, "1.2.3");
                rejects([&]() { apply_native_version(job.package, "1.2.4"); }, "wrong source release");
                check(digest(job.package) == hash, "idempotence and mismatch leave the package intact");
                auto wrong = job.entry;
                wrong.package = "not-the-component";
                rejects([&]() { (void)native_package_from(job.folder, wrong); },
                        "wrong component package identity");
            }
        }
        rejects([&]() { (void)build_only_arguments(application("boot"), "/tmp/output", "1"); },
                "BOOT parallel build-only invocation");
        auto calendar_install = package_install_command("/tmp/native.deb", true);
        check(std::find(calendar_install.begin(), calendar_install.end(), "--allow-downgrades") != calendar_install.end(),
              "Calendar historical version reset preserved");
        check(established[0].slug() == "filesystem-fat12", "FAT12 identity");
        check(application("system-monitor").repo == "System-Monitor", "system monitor identity");
        check(package_install_command("/tmp/native.deb") ==
                  Strings({"/usr/bin/apt-get", "-o", "DPkg::Lock::Timeout=-1",
                           "install", "-y", "--no-remove", "--reinstall", "/tmp/native.deb"}),
              "Native DEB transactions wait for APT locks and prohibit removals");
        const auto boot = application("boot");
        check(!infiltrator_native::queue_candidate(boot.slug()),
              "BOOT alone remains an independent direct installer");


        const std::string tag="v0.1.456", name="boot-0.1.456-native-installer.run";
        const std::string page="<a href=\"/Infiltrator-Projects/Boot/releases/download/"+tag+"/"+name+
            "\">RUN</a><clipboard-copy value=\"sha256:"+std::string(64,'a')+
            "\" aria-label=\"Copy to clipboard digest for "+name+"\"></clipboard-copy>";
        const auto direct=native_asset(boot,tag,page);
        check(direct.sha==std::string(64,'a') && direct.version=="0.1.456" &&
              direct.url=="https://github.com/Infiltrator-Projects/Boot/releases/download/"+tag+"/"+name,
              "direct GitHub release asset and digest");
        rejects([&]() { (void)native_asset(boot,tag,page+page); }, "ambiguous digest");
        rejects([&]() { (void)native_asset(boot,"v0.1.457",page); }, "unrelated release asset");
        rejects([&]() { (void)native_asset(boot,tag,""); }, "missing native installer");
        check(application("defragmenter").resource == "/Programs/Defragmenter",
              "defragmenter destination");
        const auto calendar = application("calendar");
        check(calendar.repo == "Calendar" && calendar.package == "calendar" &&
              calendar.resource == "/Programs/Calendar", "Calendar applet identity");
        rejects([&]() { (void)application("unrecognised"); }, "application");

        {
            setenv("INFILTRATOROS_SELECTED_FILESYSTEMS", "not-a-filesystem", 1);
            rejects([&]() { (void)plan(inventory("packaging")); },
                    "filesystem selection");
            unsetenv("INFILTRATOROS_SELECTED_FILESYSTEMS");
        }
        {
            std::string base = "/tmp/infiltratoros-native-unit-XXXXXX";
            std::vector<char> writable(base.begin(), base.end());
            writable.push_back(0);
            char *name = mkdtemp(writable.data());
            if (!name) throw std::runtime_error("Cannot create disposable test directory");
            fs::path path(name);
            const std::string previous = environment("DPKG_ADMINDIR");
            const bool had_admin = getenv("DPKG_ADMINDIR") != nullptr;
            std::ofstream(path / "status")
                << "Package: fixture-installed\nStatus: install ok installed\nVersion: 1\n"
                   "Architecture: all\nDescription: test\nMaintainer: Test <test@example.org>\n\n"
                   "Package: fixture-unpacked\nStatus: install ok unpacked\nVersion: 1\n"
                   "Architecture: all\nDescription: test\nMaintainer: Test <test@example.org>\n\n";
            setenv("DPKG_ADMINDIR", path.c_str(), 1);
            check(missing_packages({}).empty(), "empty prerequisites");
            check(missing_packages({"fixture-unpacked", "fixture-installed", "fixture-absent"}) ==
                  Strings({"fixture-unpacked", "fixture-absent"}), "mixed dependency state in one query");
            check(missing_packages({"fixture-installed"}).empty(), "all installed");
            if (had_admin) setenv("DPKG_ADMINDIR", previous.c_str(), 1);
            else unsetenv("DPKG_ADMINDIR");
            fs::remove(path / "status");
            Status status(path, "test-driver");
            status.write("queued", 2, "Waiting", "Native status");
            check(read_file(path / "test-driver-install.status").find("state=queued\n") == 0,
                  "atomic status contract");
            save(path / "sha.txt", "abc");
            check(digest(path / "sha.txt") ==
                  "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
                  "OpenSSL SHA-256 contract");
            fs::remove_all(path);
        }
        std::cout << "Native C++ provider contracts passed\n";
        return 0;
    } catch (const std::exception &error) {
        std::cerr << error.what() << "\n";
        return 1;
    }
}
