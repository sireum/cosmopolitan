/* SPDX-License-Identifier: BlueOak-1.0.0 */
#include "libc/elf/elf.h"
#include "libc/elf/scalar.h"
#include "libc/elf/struct/shdr.h"
#include "libc/limits.h"
#include "libc/stdckdint.h"

/**
 * Returns number of entries in ELF section header table.
 *
 * An image with `SHN_LORESERVE` or more sections stores zero in
 * `e_shnum` and the count in `sh_size` of section header zero.
 *
 * @param elf points to the start of the executable image data
 * @param mapsize is the number of bytes past `elf` we can access
 * @return section count, or zero if
 *     1. `e_shoff` was zero (image has no section headers), or
 *     2. `e_shentsize` had fewer than `sizeof(Elf64_Shdr)` bytes, or
 *     3. section header zero wasn't contained by `[elf,elf+mapsize)`, or
 *     4. the count didn't fit in an `Elf64_Word`
 */
Elf64_Word GetElfSectionCount(const Elf64_Ehdr *elf, size_t mapsize) {
  Elf64_Off end;
  const Elf64_Shdr *shdr;
  if (elf->e_shnum)
    return elf->e_shnum;
  if (elf->e_shoff <= 0)
    return 0;
  if (elf->e_shentsize < sizeof(Elf64_Shdr))
    return 0;
  if (ckd_add(&end, elf->e_shoff, sizeof(Elf64_Shdr)) || end > mapsize)
    return 0;
  shdr = (const Elf64_Shdr *)((const char *)elf + elf->e_shoff);
  if (shdr->sh_size > UINT32_MAX)
    return 0;
  return shdr->sh_size;
}
