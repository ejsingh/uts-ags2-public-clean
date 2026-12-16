# Halium 9.0 build — environment fixes (Ubuntu 24.04, no python2)

Build host: `ssh -i ~/.ssh/id_ed25519_tablet Linux machine (macOS 27.2.1)`
Tree: `~/halium-9.0`  •  Target: `halium_ags2` (`systemimage`)

Every entry is a **class-level** fix (applies to all modules), not a one-off patch.

## Toolchain drift (2019 prebuilts vs. 2024 host)

| Problem | Fix |
|---|---|
| Host prebuilt gcc/binutils from 2019 unusable | system gcc-10 / binutils symlinked over `prebuilts/gcc/linux-x86/host/x86_64-linux-glibc2.15-4.8/{bin,x86_64-linux/bin}` |
| `llvm-ar -format=gnu` rejected | `build/soong/cc/builder.go`: `--format=gnu` |
| In-tree clang replaced by host clang 18 | restored 2019 `clang.real`, `clang++.real` from git; wrappers point at `clang-6.0` |
| `missing sanitizer ignorelist` | empty `prebuilts/clang/.../clang-4691093/lib/clang/18/share/cfi_ignorelist.txt` |
| `-Werror` noise | `build/soong/cc/config/clang.go` → `ClangExtraNoOverrideCflags` (still `-Werror`) |
| **Host links fail: `liblog.so ... not found`, `undefined reference to __android_log_*`** | `build/soong/cc/config/global.go` → `hostGlobalLdflags = ["-Wl,-rpath-link,out/host/linux-x86/lib64", "-Wl,-rpath-link,out/host/linux-x86/lib"]`. Modern GNU ld refuses to resolve transitive `DT_NEEDED` of host shared libs; binutils 2.27 (2019) did it implicitly. **This one fix cleared the entire dalvikvm/libnativehelper linker wall.** |

## Python 2 → 3

Ubuntu 24.04 has no `python2`. Conversion done with `fissix` (`~/py3fix.py`).

| Area | Detail |
|---|---|
| `build/make` scripts (15) | converted; 0 syntax errors |
| `system/sepolicy/tools/insertkeys.py` | converted + str/bytes fixes (`open(path,'r')`, `line != ""`, `saxutils.escape`) |
| `external/clang/clang-version-inc.py` | rewritten (print statement, `iteritems`, int→str replace) |
| `bionic/libc/fs_config_generator.py` | `_aid_value_to_name` keyed by `int(aid.value, 0)`; py2 silently ordered `str > int`, py3 raised `TypeError` |
| `build/soong/python/binary.go` | host python binaries now launch with `python3` instead of `python2.7` (zipped "par" launcher asserted `python2.7` existed) |
| `art/tools/generate_operator_out.py` | converted to py3 |

## nanopb / protocol buffers

`external/nanopb-c` ships a py2 generator plus py2-era protobuf shims.

- Dedicated venv `~/nanopb-venv` with `protobuf==3.19.6` (system protobuf 7.x refuses old-style descriptors).
- `external/nanopb-c/generator/google/` (bundled py2 protobuf) renamed to `google.py2.bak` so the venv protobuf is used.
- `generator/proto/nanopb_pb2.py` + `plugin_pb2.py` regenerated with the tree's `aprotoc`.
- `generator/protoc-gen-nanopb` → `exec /home/linux/nanopb-venv/bin/python ...`
- `generator/nanopb_generator.py` ported: py2 shim (`unicode`/`basestring`/`long`), `functools.reduce`, `Field.__lt__/__eq__/__hash__` (was `__cmp__`), `None`-safe `max()`, `sys.stdin.buffer.read()`, `sys.stdout.buffer.write()`, `ParseFromString()` instead of `FromString()`, `"rU"` → `"r"`.

## C/C++ source fixes

- `system/netd/bpfloader/BpfLoader.cpp`: wrap `loadProg` args in `Slice(...)` (4 sites).
- `external/selinux/checkpolicy/checkpolicy.h` / `.c`: `te_assertions` is `extern` in the header, defined once in `checkpolicy.c` after the includes.
- `libnativehelper/Android.bp`: left at upstream (an earlier local edit was reverted — the real failure was the linker class above).

## Automation

`~/auto_loop.py` — build → classify → repair → rebuild (200 iterations). Rules:

1. host `-rpath-link` ldflags present
2. `-Werror` warning classes → global `-Wno-*`
3. missing sanitizer ignorelists → create
4. any `.py` in a traceback or `FAILED:` line → fix shebang + run `fissix`
5. `llvm-ar` single-dash options → `builder.go`
6. transient soong/kati hiccups → retry
7. otherwise print the distinct failing classes and stop

## Verification so far

Build has advanced from 0 %/~40 tasks to ~10 % with thousands of real targets
(libcore, boringssl, pdfium, skia, netd, art, harfbuzz, f2fs-tools, …) compiling
before each new class of failure.
