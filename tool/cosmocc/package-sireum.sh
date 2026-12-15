#!/usr/bin/env bash
set -euo pipefail

usage='Usage: package-sireum.sh BOOTSTRAP_ZIP OUTPUT_ZIP'
bootstrap_zip=$(realpath -- "${1:?$usage}")
output_zip=$(realpath -m -- "${2:?$usage}")
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
test ! -e "$output_zip"

source "$repo/tool/cosmocc/sireum-bootstrap.sh"

work=$(mktemp -d /tmp/sireum-cosmocc.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
bootstrap="$work/bootstrap"
sdk="$work/sdk"

stage_stock_toolchain "$bootstrap_zip" "$bootstrap" "$sdk"

cd "$repo"
MAKEFLAGS="COSMOCC=$bootstrap" tool/cosmocc/package.sh "$sdk"

test -s "$sdk/include/io.h"
test -s "$sdk/include/libc/calls/io.h"
for arch in x86_64 aarch64; do
  cmp "$bootstrap/libexec/gcc/$arch-linux-cosmo/16.2.0/cc1" "$sdk/libexec/gcc/$arch-linux-cosmo/16.2.0/cc1"
  for mode in '' dbg tiny sysv optlinux tinylinux; do
    lib="$sdk/$arch-linux-cosmo/lib/$mode"
    for product in crt.o crtfastmath.o libcosmo.a libcxx.a; do
      test -s "$lib/$product"
    done
  done
done

"$sdk/bin/cosmocc" --version
printf 'int main(void) { return 0; }\n' > "$work/probe.c"
"$sdk/bin/cosmocc" --coverage -c "$work/probe.c" -o "$work/probe.o"
test -s "$work/probe.gcno"
test -s "$work/.aarch64/probe.o"
test -s "$work/.aarch64/probe.gcno"
"$sdk/bin/cosmocc" "$work/probe.c" -o "$work/probe.com"
"$work/probe.com"

# A TLS getter stands in for a flag-preserving mov, so it must keep the caller's flags.
cat >"$work/tlsflags.c" <<'TLSFLAGS'
_Thread_local int tls_probe = 1;
int main(void) {
#ifdef __x86_64__
  unsigned char zf, cf;
  __asm__ volatile("or\t$1,%%eax\n\tstc\n\tcall\t__get_tls_r8\n\tsetz\t%0\n\tsetc\t%1"
                   : "=r"(zf), "=r"(cf) : : "rax", "r8", "cc", "memory");
  if (zf != 0 || cf != 1) return 1;
  __asm__ volatile("xor\t%%eax,%%eax\n\tclc\n\tcall\t__get_tls_rdx\n\tsetz\t%0\n\tsetc\t%1"
                   : "=r"(zf), "=r"(cf) : : "rax", "rdx", "cc", "memory");
  if (zf != 1 || cf != 0) return 2;
#endif
  return tls_probe - 1;
}
TLSFLAGS
"$sdk/bin/cosmocc" -O2 -mno-red-zone "$work/tlsflags.c" -o "$work/tlsflags.com"
"$work/tlsflags.com"

# Objects with 65,280 or more sections use extended section numbering.
functions=17000
awk -v n="$functions" 'BEGIN {
  print "#include <stdio.h>"
  print "_Thread_local long tls = 1;"
  for (i = 0; i < n; ++i)
    printf "__attribute__((__noinline__)) long f%d(long x) { return x * 3 + %d + tls; }\n", i, i
  print "long (*const table[])(long) = {"
  for (i = 0; i < n; ++i) printf "  f%d,\n", i
  print "};"
  print "int main(void) {"
  print "  long s = 0;"
  printf "  for (long i = 0; i < %d; ++i) s += table[i](i);\n", n
  print "  printf(\"%ld\\n\", s);"
  print "  return 0;"
  print "}"
}' > "$work/sections.c"
"$sdk/bin/cosmocc" -O1 -ffunction-sections -c "$work/sections.c" -o "$work/sections.o"
for object in "$work/sections.o" "$work/.aarch64/sections.o"; do
  count=$("$sdk/bin/x86_64-linux-cosmo-readelf" -h "$object" |
    sed -n 's/^ *Number of section headers: *//p')
  [[ "$count" =~ ^0\ \(([0-9]+)\)$ ]]
  (( BASH_REMATCH[1] >= 65280 ))
done
last=f$((functions - 1))
"$sdk/bin/x86_64-linux-cosmo-objdump" -d -j ".text.$last" "$work/sections.o" >"$work/last-x86_64.s"
grep -A1 -F "<$last>:" "$work/last-x86_64.s" >"$work/entry-x86_64.s"
grep -q -E 'xchg[[:space:]]+%ax,%ax' "$work/entry-x86_64.s"
"$sdk/bin/aarch64-linux-cosmo-objdump" -d -j ".text.$last" "$work/.aarch64/sections.o" >"$work/last-aarch64.s"
grep -q -E 'mov[[:space:]]+x[0-9]+, x28' "$work/last-aarch64.s"
if grep -q -E 'mrs[[:space:]]+x[0-9]+, tpidr_el0' "$work/last-aarch64.s"; then
  printf 'fixupobj left a TLS register read in %s\n' "$last" >&2
  exit 1
fi
"$sdk/bin/cosmocc" "$work/sections.o" -o "$work/sections.com"
test "$("$work/sections.com")" = "$((2 * functions * (functions - 1) + functions))"

find "$sdk" -type l -print0 >"$work/links"
while IFS= read -r -d '' link; do
  target=$(realpath -e -- "$link")
  if [[ "$target" != "$sdk/"* || ! -f "$target" ]]; then
    printf 'Invalid SDK file alias: %s -> %s\n' "$link" "$target" >&2
    exit 1
  fi
done <"$work/links"

# Builds key a Cosmopolitan SDK on this content manifest, not on its driver script.
(cd "$sdk" && find . -type f ! -path ./sireum-sdk.sha256 -print0 | LC_ALL=C sort -z |
  xargs -0 sha256sum) >"$work/sireum-sdk.sha256"
mv -T "$work/sireum-sdk.sha256" "$sdk/sireum-sdk.sha256"
(cd "$sdk" && sha256sum --quiet --check sireum-sdk.sha256)

cd "$sdk"
shopt -s dotglob
bsdtar -a -L -cf "$work/cosmocc.zip" -- *
unzip -tq "$work/cosmocc.zip"
mv -T --no-clobber "$work/cosmocc.zip" "$output_zip"
test ! -e "$work/cosmocc.zip"
