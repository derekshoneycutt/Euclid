# Euclid

Euclid is a geometric visualization and sandbox for viewing geometric constructions based
on pen, compass, and plane constructions. We focus on Euclid's Elements, and we also
include sections such as Proclus's Commentaries, Hilbert's Foundations of Geometry, and
algebraic demonstrations.

This is primarily a Julia-focused application at the surface, utilizing the interactive
nature of the langauge for animations and a REPL-like Terminal. Featuring the
[JuliaMono](https://juliamono.netlify.app/) font, available under the OFL/SIL license.

The code and documentation of this project is under The Unlicense, being public domain.

The core application is coded in Odin, with SDL3 and SDL_GPU used for rendering.

1. [Building from Source](#building-from-source)
1. [Questions?](#questions)
    1. [Q: Why?](#q-why)
    1. [Q: What's the utility?](#q-whats-the-utility)
    1. [Q: What about AI?](#q-what-about-ai)
    1. [Q: Why 2 languages?](#q-why-2-languages)
    1. [Q: Are there any more build and verification options?](#q-are-there-any-more-build-and-verification-options)
    1. [Q: Where should I start if I want in the code?](#q-where-should-i-start-if-i-want-in-the-code)

![Screenshot](./screen.gif)

## Building from Source

Clone the repository, configure one preset, then build it. CMake configuration
verifies the toolchain; build targets bootstrap the required Julia environments
before invoking the project-specific Julia driver. Before running Julia tests
directly in a fresh checkout, run
`cmake --build --preset default --target configure` to bootstrap those environments.

### Configure and build

```bash
git clone --recurse-submodules https://github.com/derekshoneycutt/Euclid.git
cd Euclid
cmake --preset default
cmake --build --preset default
cmake --build --preset default --target run
```

For an existing checkout, initialize all nested dependencies with
`git submodule update --init --recursive` before configuring.

The same commands work from Unix shells and PowerShell. Presets keep CMake metadata
isolated under `.build/cmake/` while preserving Euclid's existing outputs under
`bin/` and `.build/debug/`.

Source builds require CMake 3.28 or newer, Ninja, Odin, and Julia, with each tool
available on PATH. HarfBuzz and its runtime dependencies use `HarfBuzz_jll` from the
Julia project by default, so a separate HarfBuzz installation is not required.
JLL linkage supplies both the artifact library and its linker search directory
so Odin's named HarfBuzz import resolves without a system development package.
Linux, macOS, and Windows font rasterization uses the pinned `FreeType2_jll`
library and matching headers; a separate FreeType installation is not required.

### Unix (Linux/macOS) requirements

On Linux and macOS, builds require SDL3 and SDL_image 3.4 development files
discoverable through `pkg-config`, and `glslc` from shaderc.
Linux x86-64 builds use the checked-in, checksum-validated shadercross and SPIR-V
Tools payload under `libs/sdl_shadercross/bin/linux64`. It requires glibc 2.35+
and libstdc++ with GLIBCXX_3.4.29+ (Ubuntu 22.04 or newer), does not require the
shadercross submodule, and never falls back to building it. Other Linux
architectures are not supported by this provider. See its
[maintenance guide](libs/sdl_shadercross/bin/linux64/README.md).
Apple Silicon macOS uses the matching checked-in, checksum-validated tools under
`libs/sdl_shadercross/bin/macos_arm64`, including SPIR-V Tools and the DXC library
closure. No platform requires the shadercross source submodule or builds it during
ordinary application builds. [Source pin](libs/sdl_shadercross/source-pin.toml)
records the upstream commit shared by all three providers; each binary manifest
records dependency commits, licenses, and hashes. See the
[macOS maintenance guide](libs/sdl_shadercross/bin/macos_arm64/README.md).

GitHub Actions uses Node 24-based actions; Node is not an application build
dependency. The Linux CI job installs shaderc and builds checksum-verified
SDL3 3.4.16 and SDL_image 3.4.6 development libraries from their release archives,
matching the versions recorded in the Windows SDL manifest.
Its native package setup follows SDL's
[Ubuntu build dependencies](https://wiki.libsdl.org/SDL3/README-linux#build-dependencies),
including `libxss-dev` for X11 screensaver support, rather than disabling
backends to bypass missing development packages.

On Apple Silicon macOS, install the Xcode command-line tools and the Homebrew packages
`sdl3`, `sdl3_image`, `pkg-config`, and `shaderc`. Intel and universal
macOS builds are not yet supported.

Unix source and distribution builds may intentionally select system HarfBuzz with
`EUCLID_HARFBUZZ_PROVIDER=system`. This mode also requires `pkg-config` and the
HarfBuzz development package: install `harfbuzz-devel` on Fedora,
`libharfbuzz-dev` on Debian/Ubuntu, or `harfbuzz` and `pkg-config` through Homebrew
on macOS. Use the `system-harfbuzz` CMake preset to select and validate this mode.

### Windows requirements

- `MSVC Toolchain` : Odin will require MSVC tools installed on the system.
- `gendef` : used in the script to bridge the fact that Julia is not built with
  the same toolchain as Odin uses to build binaries. `gendef` can be installed via e.g.
  Strawberry Perl or MSYS2.

The x64 SDL3, SDL_image, and libpng runtime payload and MSVC import libraries
are checked in under `libs/sdl/bin/win64`; `manifest.toml` records their versions,
licenses, and hashes. The matching checked-in shadercross CLI, SPIR-V tools, and DLL
closure are under `libs/sdl_shadercross/bin/win64`; ordinary Windows builds do not
require an external SDL3 development package or a local shadercross source build.
Windows supports only the default `HarfBuzz_jll` provider.

### Presets

```bash
cmake --preset default
cmake --preset debug
cmake --preset strict
cmake --preset system-harfbuzz  # Unix only
```

Build the matching configuration with `cmake --build --preset PRESET`. The debug
preset retains synchronized diagnostics and `.build/debug/` outputs. The strict
preset enables Odin vet, strict style, disallowed `do`, and warnings-as-errors.

### Build and test targets

```bash
cmake --build --preset default --target assets
cmake --build --preset default --target unit
cmake --build --preset default --target vet
cmake --build --preset default --target check
cmake --build --preset default --target harness
cmake --build --preset default --target sysimage
cmake --build --preset default --target wiki
cmake --build --preset default --target check-wiki
```

`check` is the canonical complete verification gate. CMake reserves `test` for
CTest's selectable suites:

```bash
ctest --preset unit
ctest --preset all
```

The generator-owned `clean` target removes CMake-known outputs. The `clean-all`
target invokes Euclid's comprehensive generated-artifact cleanup without deleting
the active `.build/cmake/` trees.

### Parameterized commands

Keep using the Julia driver directly when an operation takes paths or frequently
changing options:

```bash
julia tools/make.jl check src/dynview
julia tools/make.jl stats src/main.odin --line=310
julia tools/make.jl evidence capabilities
julia tools/make.jl unit odin
julia tools/make.jl run --debug -- --diagnostics=.build/debug/euclid.log
```

## Questions?

### Q: Why?

Because Euclid is *fun*, and rendering fun drawings of Elements is *fun*. It is also quite
educational and works out the brain a bit. You should try such things sometimes.

### Q: What's the utility?

Well, it is educational!

It's also seriously just *fun*.

### Q: What about AI?

First, my general policy on AI is this: I will not accept code in this project that cannot
be thoroughly explained and followed up on by a human coder. I do read and work on every
line of code in this project myself, regardless of where that code has come from--be it
the old depths of stack overflow, my brain, someone else's brain, some AI tool or another,
or some other tool. As for content that is included in the app (including animation text
primarily), I am on Zero AI here. The current development state already has some of these
hardly more than temporary notes at the moment, but since so much of it is given by formal
translations and existing tech, there should be no reason to need AI for this content.
All animation content is to be either from one of these sources or hand written by
a human.

If I accept contributions in the future, the expectation is that you release the code into
the public domain and take ownership of the request. I expect to be able to understand the
code change in review, and I expect a human to interact with. I will just reject anything
that becomes clear it is just a robot pointed at me. Since this is a public domain project
you must include a declaration your right to release it into public domain and a
declaration that you are doing so for this project.

I do see this as an educational project. I am certainly expanding my understanding of
geometry as I explore it, and I am learning a lot about graphics programming. Sometimes my
code sucks, and even AI will gladly point it out the second someone points a code review
agent at it. The code suggested by AI is quite often absolute shit without modification.
The danger here is that AI code makes it easy to not think yourself about the code, on top
of any other ethical concerns, and that would be counter to this project entirely. As
such, human involvement through-and-through is an **absolute requirement**.

I have added a comprehensive, opinionated static analysis engine for this project; I did
this *even moreso* because I forget things and do embarrassingly stupid things even when I
am coding by hand, but it helps against bad AI code, too. If an AI driver cannot explain
how they have gotten code through this static analysis in this project, I'm not really
interested in their code. I think that is a strong enough stance.

### Q: Why 2 languages?

Because saying "Odin-Julia Bridge" is *fun*.

This whole thing began using Julia with Makie to draw Euclid's Elements inside Jupyter
notebooks. Ultimately, it became quite clear that what I was looking for was not a great
fit to that model, and I froze on it a bit.

I had some thoughts about making a C application for this project, but I was not very
excited about it at any given moment. Julia has lagged a bit in getting a stand-alone
executable route, so it seemed unlikely to go purely Julia for quite a while. This has
been changing as Julia community continues pursuing their one language paradigm, but alas,
here I am. As I was doing another project exploring 76 different programming languages, I
encountered Odin and enjoyed working with it. On a whim, I was playing with a basic
kinematic system in Odin when it occurred to me it would be a great basis for this
Euclid project.

Ultimately, having a strong solid application base with manual memory management and
potential for optimizations at a relatively low level combined with an intentionally fast,
JIT compiled, GC managed language on the individual animation level has its own
advantages. I probably would not actually choose this without the unique history of this
project, but it is actually quite an enjoyable programming experience between the two.
They are different languages, but both offer language-level tools for the kind of maths
used in this project that just make it an enjoyable experience!

### Q: Are there any more build and verification options?

The Julia build driver provides focused parameterized commands when the CMake
targets above are not enough.

```text
Usage: julia tools/make.jl COMMAND [ARGUMENTS]

Commands:
  help                         Show this help text.
  build [--debug] [--strict]   Build the application and assets.
  run [--debug] [--strict] [-- APP_ARGS]
                 Build and run the application.
  run-only [--debug] [-- APP_ARGS]
                 Run an existing application binary.
  assets                       Build assets.pkg only.
  sysimage [--debug] [--strict]
                 Force rebuilding the Julia sysimage, application, and assets.
  harness                      Build and run the deterministic headless harness.
  unit [julia|odin] [OPTS]     Run all application tests or one language suite.
  vet [OPTS]                   Build and analyze the repository.
  test [OPTS]                  Run the complete verification gate.
  check [PATH] [OPTS]          Analyze PATH; defaults to the repository.
  stats FILE [OPTS]            Show targeted source statistics.
  analyzer-test                Run the analyzer's own test suite.
  wiki                         Generate the publishable Wiki artifact.
  check-wiki                   Verify that the Wiki artifact is current.
  clean                        Delete generated build artifacts.

Verification options (forwarded by vet and test):
    --verbosity=0|1|2   Summary, details, or complete trace output.
    --verbose           Alias for --verbosity=2.
    --color=auto|always|never
    --format=text|json  Select human or complete machine output.
    --settings=PATH     Load analyzer settings from PATH.
    --report=PATH       Write the compact Markdown analysis report.
    --full-report=PATH  Write the comprehensive Markdown analysis report.
```

The harness target is intended for semantic trace and deterministic scenario work. Its
underlying executable accepts a smaller control surface:

```text
Usage: euclid_harness --asset-root=PATH --animation-id=UUID --steps=N --trace-output=PATH [--scenario=NAME]
```

`julia tools/make.jl harness` builds and runs the default harness scenario and writes the
resulting canonical binary trace to `bin/semantic-trace-harness.bin`. Query that bare
trace or a scenario bundle through the same evidence command:

```sh
julia tools/make.jl evidence query bin/semantic-trace-harness.bin \
  --kind=animation_tick_committed
julia tools/make.jl evidence query .build/scenarios/SCENARIO-RUN --failures
```

Application `--semantic-trace-output=PATH` remains the explicit JSONL export for
human-readable traces.

### Q: Where should I start if I want in the code?

I have added an initial architecture summary and coding standards that can be your guides.

- [Architecture Summary](docs/wiki/Guides/ArchitectureSummary.md): describes the several
  modules, boundaries, etc., and how they fit together. Includes important code files to
  start with.
- [Coding Standards](docs/wiki/Guides/CodingStandards.md): describes how any new code
  should be written

Some additional documentation is also available in the wiki, including the above:

- [Euclid Wiki](https://github.com/derekshoneycutt/Euclid/wiki):
 published project documentation.
- [Code Reference](https://github.com/derekshoneycutt/Euclid/wiki/Code/Home):
 generated Odin and Julia API documentation.

Generate the complete publishable Wiki artifact locally with
`julia tools/make.jl wiki`. The artifact is written to ignored `bin/wiki/`. Run
`julia tools/make.jl check-wiki` to compare it against a fresh generation without
modifying the retained artifact.
