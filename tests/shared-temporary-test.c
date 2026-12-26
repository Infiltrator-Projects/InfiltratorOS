// SPDX-License-Identifier: GPL-3.0-or-later
#define _GNU_SOURCE
#include "../packaging/shared-temporary.h"
int main(int argc, char **argv)
{
    return argc == 3 && prepare_shared_temporary(argv[1], argv[2]) == 0 ? 0 : 1;
}
