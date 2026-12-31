# JNIC 3.7.0

A readable Java source tree for JNIC 3.7.0, which translates Java bytecode to
native code with Zig and packages the result as a single jar. Class and member
names and structure are intact so the engine can be read, built and maintained
as ordinary source.

## requirements

- JDK 11 or newer (tested on 25)
- Zig 0.10.1 or newer: beside the jar, on PATH, or pointed to by `JNIC_ZIG`

## build

```
./gradlew shadowJar
```

output: `build/libs/jnic-3.7.0-all.jar`

On Windows: `./gradlew.bat shadowJar` or `./build.ps1`.

## run

```
java -jar build/libs/jnic-3.7.0-all.jar <inputJAR> <outputJAR> <configFile> [-debug]
```

`<configFile>` is a `<jnic>` XML document:

- `<options>`: `stringObf`, `flowObf`, `useIntrinsics`, `fastCompile`
- `<targets>`: any of `WINDOWS_X86_64`, `WINDOWS_AARCH64`, `MACOS_X86_64`,
  `MACOS_AARCH64`, `LINUX_X86_64`, `LINUX_AARCH64`
- optional `<include>` / `<exclude>` method patterns and
  `<includeAnnotation>` / `<excludeAnnotation>`

`test/all-features.xml` turns on every option with every target enabled.

## tests

`test/` holds gates that translate real programs with every option on and
check the results:

- `test/smoke.sh` - the small `Smoke.java` program; output compared to the
  plain run.
- `test/regression-commons-lang.sh` - Apache Commons Lang, then a smoke
  program that calls into builders, tuples, enums and exception handling and
  checks the returned values.
- `test/regression-guava.sh` - Guava (compile-only dependencies on the
  classpath), with its own smoke program.
- `test/regression-javaobfuscatortest.sh` - the standalone
  JavaObfuscatorTest program; output compared to the plain jar. Its
  reflection tests look classes and resources up by literal name and count
  class members, so for the ZKM step that package keeps its names and is
  excluded from the features that add members.

Each takes `<jnic-jar> [zkm-jar]`: with only the JNIC jar the target is
translated by JNIC alone; with `lib/zkm27.jar` as the second argument it is
first run through ZKM (every feature) and then through JNIC.

`.github/workflows/regression.yml` runs these gates on Linux, macOS and
Windows, both with JNIC alone and with ZKM followed by JNIC.
`.github/workflows/release.yml` builds, runs the same gates and publishes the
jar on a `v*` tag.

## legal

- **Affiliation:** independent community project. Not an official JNIC
  product, not approved by or associated with the original author.
- **Assets & code:** no proprietary assets or original source are distributed
  directly in this repository. All third-party assets and code belong to their
  respective owners.
