/* SPDX-License-Identifier: BlueOak-1.0.0 */
#include "libc/elf/elf.h"
#include "libc/elf/scalar.h"
#include "libc/elf/struct/shdr.h"
#include "libc/stdckdint.h"

/**
 * Returns section header object at `elf.section[i]`.
 *
 * Unlike GetElfSectionHeaderAddress(), this takes a full section header
 * table index, so it reaches every section of an image that uses
 * extended section numbering.
 *
 * @param elf points to the start of the executable image data
 * @param mapsize is the number of bytes past `elf` we can access
 * @param i is the index of the section header
 * @return pointer to section header within image, or null if
 *     1. `i` wasn't less than GetElfSectionCount(), or
 *     2. `e_shoff` was zero (image has no section headers), or
 *     3. `e_shentsize` had fewer than `sizeof(Elf64_Shdr)` bytes, or
 *     4. section header wasn't contained by `[elf,elf+mapsize)`, or
 *     5. an arithmetic overflow occurred
 */
Elf64_Shdr *GetElfSectionHeader(const Elf64_Ehdr *elf,  //
                                size_t mapsize,         //
                                Elf64_Word i) {         //
  Elf64_Off off, end;
  if (i >= GetElfSectionCount(elf, mapsize))
    return 0;
  if (elf->e_shoff <= 0)
    return 0;
  if (elf->e_shentsize < sizeof(Elf64_Shdr))
    return 0;
  if (ckd_mul(&off, (Elf64_Off)i, elf->e_shentsize) ||
      ckd_add(&off, off, elf->e_shoff) ||
      ckd_add(&end, off, sizeof(Elf64_Shdr)) || end > mapsize)
    return 0;
  return (Elf64_Shdr *)((char *)elf + off);
}
