// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef INFILTRATOROS_NATIVE_BUILD_QUEUE_H
#define INFILTRATOROS_NATIVE_BUILD_QUEUE_H

#include "native-datatype-path.h"
#include <array>
#include <string_view>

// The signed run catalogue supplies jobs; resource admission supplies concurrency.
namespace infiltrator_native {
// The registry covers applications and independently installed system libraries for release discovery,
// the dispatcher and the build queue. BOOT is the initial, direct handoff after component selection.
struct ApplicationContract {
    std::string_view slug, repository, package, resource;
    bool queued;
};
inline constexpr std::array<ApplicationContract, 14> application_contracts{{
    {"system-monitor", "System-Monitor", "system-monitor", "/Programs/System Monitor", true},
    {"calculator", "Calculator", "calculator", "/Programs/Calculator", true},
    {"calendar", "Calendar", "calendar", "/Programs/Calendar", true},
    {"files", "Files", "files", "/Programs/Files", true},
    {"defragmenter", "Defragmenter", "defragmenter", "/Programs/Defragmenter", true},
    {"image-viewer", "Image-Viewer", "image-viewer", "/Programs/Image Viewer", true},
    {"intuition", "Intuition", "intuition", "/System/Libraries/Interface/Intuition.so", true},
    {"gadtools", "GadTools", "gadtools", "/System/Libraries/Interface/GadTools.so", true},
    {"asl", "ASL", "asl", "/System/Libraries/Interface/ASL.so", true},
    {"graphics", "Graphics", "graphics", "/System/Libraries/Interface/Graphics.so", true},
    {"expansion", "Expansion", "expansion", "/System/Libraries/Expansion.so", true},
    {"filesystem", "Filesystem", "filesystem", "/System/Libraries/Filesystem.so", true},
    {"dos", "DOS", "dos", "/System/Libraries/DOS.so", true},
    {"boot", "Boot", "infiltrator-boot", "/boot/efi/EFI/InfiltratorOS/BOOT/BOOTX64.EFI", false}
}};
inline constexpr std::size_t queued_application_count() {
    std::size_t count = 0;
    for (const auto &entry : application_contracts) if (entry.queued) ++count;
    return count;
}
inline constexpr auto queued_applications = [] {
    std::array<std::string_view, queued_application_count()> result{};
    std::size_t index = 0;
    for (const auto &entry : application_contracts)
        if (entry.queued) result[index++] = entry.slug;
    return result;
}();
inline constexpr bool desktop_library(std::string_view slug) {
    return slug == "intuition" || slug == "gadtools" || slug == "asl" || slug == "graphics";
}
inline constexpr bool storage_library(std::string_view slug) {
    return slug == "expansion" || slug == "filesystem" || slug == "dos";
}
inline constexpr bool system_library(std::string_view slug) {
    return desktop_library(slug) || storage_library(slug);
}
inline bool queue_application(std::string_view name) {
    for (const auto app : queued_applications) if (name == app) return true;
    return false;
}
inline bool queue_candidate(std::string_view name) {
    return queue_application(name) || name.substr(0, 11) == "filesystem-" ||
           name.substr(0, 9) == "calendar-" || name.substr(0, 6) == "clock-" ||
           native_datatype_folder(name.data(), name.size()) != nullptr;
}
} // namespace infiltrator_native

#endif
