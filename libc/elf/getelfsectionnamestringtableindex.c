/* SPDX-License-Identifier: BlueOak-1.0.0 */
#include "libc/elf/def.h"
#include "libc/elf/elf.h"
#include "libc/elf/struct/shdr.h"

/**
 * Returns section header table index of section name string table.
 *
 * An image whose index is `SHN_LORESERVE` or more stores `SHN_XINDEX`
 * in `e_shstrndx` and the index in `sh_link` of section header zero.
 *
 * @param elf points to the start of the executable image data
 * @param mapsize is the number of bytes past `elf` we can access
 * @return section index, or `SHN_UNDEF` if `e_shstrndx` held any other
 *     reserved index or section header zero was unreadable
 */
Elf64_Word GetElfSectionNameStringTableIndex(const Elf64_Ehdr *elf,
                                             size_t mapsize) {
  const Elf64_Shdr *shdr;
  if (elf->e_shstrndx < SHN_LORESERVE)
    return elf->e_shstrndx;
  if (elf->e_shstrndx != SHN_XINDEX)
    return SHN_UNDEF;
  if (!(shdr = GetElfSectionHeader(elf, mapsize, 0)))
    return SHN_UNDEF;
  return shdr->sh_link;
}
