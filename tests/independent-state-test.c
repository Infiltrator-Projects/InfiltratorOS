// SPDX-License-Identifier: GPL-3.0-or-later
#define _POSIX_C_SOURCE 200809L
#include "../independent/system-state.h"
#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void fixture(const char *path, const char *value)
{
    int fd = open(path, O_CREAT | O_TRUNC | O_WRONLY, 0600);
    assert(fd >= 0);
    assert(write(fd, value, strlen(value)) == (ssize_t)strlen(value));
    assert(!close(fd));
}

int main(void)
{
    char dir[] = "/tmp/infiltrator-state-XXXXXX";
    assert(mkdtemp(dir));
    char state[256], pending[256];
    assert(snprintf(state,sizeof state,"%s/boot-count",dir)>0);
    assert(snprintf(pending,sizeof pending,"%s/.boot-count.pending",dir)>0);
    unsigned long long count=99;
    assert(!boot_count_update(dir,&count) && count==1);
    assert(!boot_count_update(dir,&count) && count==2);
    fixture(pending,"uncommitted\n");
    assert(!boot_count_update(dir,&count) && count==3);
    assert(access(pending,F_OK)==-1 && errno==ENOENT);
    fixture(state,"3x\n");
    assert(boot_count_update(dir,&count)==-1 && errno==EINVAL && count==3);
    fixture(state,"18446744073709551615\n");
    assert(boot_count_update(dir,&count)==-1 && errno==EOVERFLOW && count==3);
    assert(!unlink(state));
    assert(!symlink("/dev/null",state));
    assert(boot_count_update(dir,&count)==-1 && errno==ELOOP && count==3);
    assert(!unlink(state));
    assert(!rmdir(dir));
    puts("INDEPENDENT_SYSTEM_STATE_PASS");
    return 0;
}
