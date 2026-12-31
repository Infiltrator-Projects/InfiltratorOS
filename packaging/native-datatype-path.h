/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef INFILTRATOROS_NATIVE_DATATYPE_PATH_H
#define INFILTRATOROS_NATIVE_DATATYPE_PATH_H
#include <stddef.h>
#include <string.h>

/* The build queue, package path check and progress UI accept the same names. */
static inline const char *native_datatype_folder(const char *slug, size_t length)
{
    /* Image Viewer is an application with its own installer and menu entry. */
    if (length == sizeof("image-viewer") - 1 && memcmp(slug, "image-viewer", length) == 0)
        return NULL;
    static const struct { const char *prefix, *folder; } groups[] = {
        {"image-", "Images"}, {"video-", "Video"}, {"audio-", "Audio"},
        {"archive-", "Archives"}, {"document-", "Documents"}
    };
    for (size_t i = 0; i < sizeof groups / sizeof groups[0]; ++i) {
        const size_t n = strlen(groups[i].prefix);
        if (length > n && memcmp(slug, groups[i].prefix, n) == 0)
            return groups[i].folder;
    }
    return NULL;
}
#endif
