
<a id="readme-top"></a>
<!--
*** README format from https://github.com/othneildrew/Best-README-Template
-->

<!-- PROJECT LOGO -->
<br />
<div align="center">
  <a href="https://github.com/derekshoneycutt/Euclid">
    <img src="assets/compass_icon.png" alt="Logo" width="80" height="80">
  </a>

# Euclid

  <p align="center">
    Euclid is a geometric visualization and sandbox for viewing geometric constructions
based on pen, compass, and other tool constructions. We focus on Euclid's Elements, and we
also include sections such as Proclus's Commentaries, Hilbert's Foundations of Geometry,
and much more.
    <br />
    <a href="https://github.com/derekshoneycutt/Euclid/wiki/Guides">
        <strong>Explore the docs »</strong></a>
    <br />
    <br />
    <a href="https://github.com/derekshoneycutt/Euclid/issues/new?labels=bug&template=bug-report---.md">
        Report Bug</a>
    &middot;
    <a href="https://github.com/derekshoneycutt/Euclid/issues/new?labels=enhancement&template=feature-request---.md">Request Feature</a>
  </p>
</div>



<!-- TABLE OF CONTENTS -->
<details>
  <summary>Table of Contents</summary>
  <ol>
    <li>
      <a href="#about-the-project">About The Project</a>
    </li>
    <li>
      <a href="#getting-started">Getting Started</a>
      <ul>
        <li><a href="#configure-and-build">Configure and build</a></li>
        <li><a href="#unix-linuxmacos-requirements">
            Unix (Linux/macOS) requirements</a></li>
        <li><a href="#windows-requirements">Windows requirements</a></li>
        <li><a href="#presets">Presets</a></li>
        <li><a href="#build-and-test-targets">Build and test targets</a></li>
        <li><a href="#parameterized-commands">Parameterized Commands</a></li>
      </ul>
    </li>
    <li><a href="#roadmap">Roadmap</a></li>
    <li><a href="#contributing">Contributing</a></li>
    <li><a href="#license">License</a></li>
    <li><a href="#contact">Contact</a></li>
    <li>
        <a href="#questions">Questions?</a>
        <ul>
            <li><a href="#q-why">Q: Why?</a></li>
            <li><a href="#q-whats-the-utility">Q: What's the utility?</a></li>
            <li><a href="#q-what-about-ai">Q: What about AI?</a></li>
            <li><a href="#q-why-2-languages">Q: Why 2 languages?</a></li>
            <li><a href="#q-are-there-any-more-build-and-verification-options">
                Q: Are there any more build and verification options?</a></li>
            <li><a href="#q-where-should-i-start-if-i-want-in-the-code">
                Q: Where should I start if I want in the code?</a></li>
            <li><a href="#q-what-is-the-accessibility">
                Q: What is the accessibilty?</a></li>
            <li><a href="#q-what-about-localization">Q: What about localization?</a></li>
        </ul>
    </li>
  </ol>
</details>



<!-- ABOUT THE PROJECT -->
## About The Project

![Euclid Screen Shot](./screen.gif)

The core application is coded in Odin, with SDL3 and SDL_GPU used for rendering.

From a user perspective, this is primarily a Julia-focused application at the surface,
utilizing the interactive nature of the langauge for animations and a REPL-like Terminal.

Featuring the [JuliaMono](https://juliamono.netlify.app/) font, available under the
OFL/SIL license.

Drawing sound drawing-looped.wav derived from a sound effect by darrenpasemko --
[https://freesound.org/s/437315/](https://freesound.org/s/437315/) --
License: Creative Commons 0

Icons are primarily included from [lucide](https://lucide.dev/), under
[ISC and MIT licenses](assets/icons/lucide/1.91.0/LICENSE).

<p align="right">(<a href="#readme-top">back to top</a>)</p>



<!-- GETTING STARTED -->
## Getting Started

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

<p align="right">(<a href="#readme-top">back to top</a>)</p>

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

<p align="right">(<a href="#readme-top">back to top</a>)</p>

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

<p align="right">(<a href="#readme-top">back to top</a>)</p>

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
cmake --build --preset default --target wiki-guides
cmake --build --preset default --target check-guides
cmake --build --preset default --target check-bridge
```

`check` is the canonical product verification gate. It runs the validated build,
application tests, authored Guide and bridge validation, and repository analysis.
The generated Code reference is opt-in through `wiki` and `check-wiki`. Julia test
passes are cached locally; use `--force` to rerun them. When changing the analysis
engine, use `julia tools/make.jl test --with-analysis` to additionally run analyzer
regression tests and analyzer self-analysis. CMake reserves `test` for
CTest's selectable suites:

```bash
ctest --preset unit
ctest --preset all
```

The generator-owned `clean` target removes CMake-known outputs. The `clean-all`
target invokes Euclid's comprehensive generated-artifact cleanup without deleting
the active `.build/cmake/` trees.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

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

<p align="right">(<a href="#readme-top">back to top</a>)</p>


<!-- ROADMAP -->
## Roadmap

See [Roadmap](Roadmap.md) for the current roadmap on the current version.

<!--See the [open issues](https://github.com/derekshoneycutt/Euclid/issues) for a
full list of proposed features (and known issues). -->

<p align="right">(<a href="#readme-top">back to top</a>)</p>



<!-- CONTRIBUTING -->
## Contributing

If I accept contributions in the future, the expectation is that you release the code into
the public domain and take ownership of the request. I expect to be able to understand the
code change in review, and I expect a human to interact with. I will just reject anything
that becomes clear it is just a robot pointed at me. Since this is a public domain project
you must include a declaration your right to release it into public domain and a
declaration that you are doing so for this project.

1. Fork the Project
2. Create your Feature Branch (`git checkout -b feature/AmazingFeature`)
3. Commit your Changes (`git commit -m 'Add some AmazingFeature'`)
4. Push to the Branch (`git push origin feature/AmazingFeature`)
5. Open a Pull Request

<p align="right">(<a href="#readme-top">back to top</a>)</p>



<!-- LICENSE -->
## License

Distributed under The Unlicense. See `LICENSE` for more information.

<p align="right">(<a href="#readme-top">back to top</a>)</p>



<!-- CONTACT -->
## Contact

Project Link:
[https://github.com/derekshoneycutt/Euclid](https://github.com/derekshoneycutt/Euclid)

<p align="right">(<a href="#readme-top">back to top</a>)</p>



<!-- Questions and Answers -->

## Questions?

### Q: Why?

Because Euclid is *fun*, and rendering fun drawings of Elements is *fun*. It is also quite
educational and works out the brain a bit. You should try such things sometimes.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

### Q: What's the utility?

Well, it is educational!

It's also seriously just *fun*.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

### Q: What about AI?

First, my general policy on AI is this: I will not accept code in this project that cannot
be thoroughly explained and followed up on by a human coder. I do read and work on every
line of code in this project myself, regardless of where that code has come from--be it
the old depths of stack overflow, my brain, someone else's brain, some AI tool or another,
or some other tool. As for content that is included in the app (including animation text
primarily), we have Zero AI as the policy here. Since so much of the textual content is
given by formal texts and translations, there should be no reason to need AI for this
content. All animation content is to be either from one of these sources or hand written
by a human (which the original sources also were).

If I accept contributions in the future, the expectation is that you release the code into
the public domain and take ownership of the request. I expect to be able to understand the
code change in review, and I expect a human to interact with. I will just reject anything
that becomes clear it is just a robot pointed at me. Since this is a public domain project
you must include a declaration your right to release it into public domain and a
declaration that you are doing so for this project.

I do see this as an educational project. I am certainly expanding my understanding of
geometry as I explore it, and I am learning a lot about graphics programming. The danger
here is that AI code makes it easy to not think for yourself about the code, and that
would be counter to this project entirely, on top of any other ethical concerns. As
such, human involvement through-and-through is an **absolute requirement**.

Being an unemployed software engineer in 2026 has meant figuring out how to demonstrate to
potential employers that I can utilize AI in my coding practices. It is worth disclosing
that I have practiced the employer required AI-assisted coding in this project.
In particular, evaluating the use of several different "AI" strategies to provide
additional analysis of the code has been enlightening on what the reality of the hype is.
Some code, especially all unit tests, has been developed from some initial code
generation with AI. In these cases, the design was entirely my own, and I continue to
actively work on the code the old way, regardless of where it came from.
This is not permission to generate a ton of slop code and try adding it to the project.
Quite the opposite. The above requirement of human ownership is one I continue to take
seriously regardless of where any of the code first originated.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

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

<p align="right">(<a href="#readme-top">back to top</a>)</p>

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
    test [OPTS]                  Run the verification gate.
    check [PATH] [OPTS]          Analyze PATH; defaults to the repository.
    stats FILE [OPTS]            Show targeted source statistics.
    evidence COMMAND [ARGS]      Inspect canonical scenario evidence bundles.
    scenario NAME [--format=text|json]
                                 Build debug and run one named scenario.
    scenario --all [--format=text|json]
                                 Build debug and run the scenario corpus.
    scenario --list [--format=text|json]
                                 List public names, categories, and workflows without building.
    accesskit-abi                Validate the pinned AccessKit C host ABI.
    accessibility-tree           Validate Linux AT-SPI controls and interfaces.
    accessibility-macos          Validate macOS Phase 3 AX controls.
    accessibility-windows        Validate Windows Phase 1 UIA root and button.
    analyzer-test                Run the analyzer's own test suite.
    sqlite-runner                Build/reuse the strict exact-provider SQLite runner;
                                 print its cached executable path.
    sqlite-runner-test           Build and test the disposable SQLite protocol runner.
    sqlite-adoption-test         Validate first-party SQL cases, coverage and policy.
    wiki                         Generate the publishable Wiki artifact.
    check-wiki                   Verify that the Wiki artifact is current.
    wiki-guides                  Generate authored Guides and shared Wiki navigation.
    check-guides                 Validate authored Guides and Wiki composition.
    check-bridge                 Validate Odin-Julia bridge signatures and docs.
    clean                        Delete generated build artifacts.

Build options:
    --debug             Build with -debug -o:none under .build/debug.
    --strict            Build with strict Odin validation flags.

Verification options (forwarded by vet and test):
    --verbosity=0|1|2   Summary, details, or complete trace output.
    --verbose           Alias for --verbosity=2.
    --color=auto|always|never
    --format=text|json  Select human or complete machine output.
    --settings=PATH     Load analyzer settings from PATH.
    --report=PATH       Write the compact Markdown analysis report.
    --full-report=PATH  Write the comprehensive Markdown analysis report.
    --with-analysis     Include analyzer tests and self-analysis (test only).

Targeted statistics examples:
    julia tools/make.jl stats src/view/view.odin
    julia tools/make.jl stats tools/make.jl --function=run_plan_build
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

<p align="right">(<a href="#readme-top">back to top</a>)</p>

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
modifying the retained artifact. The normal gate validates authored Guides and the
bridge without generating Code pages; use `check-guides` and `check-bridge` for
those focused checks. `wiki-guides` writes the authored artifact to `bin/wiki-guides/`.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

### Q: What is the accessibility?

I aim to have a significant focus on accessibility in this project. This initiative is a
work in progress. As the main developer, I have a long professional history tieing into
voice recognition and other accessibility tooling for applications, and I wish to
challenge myself to do the best accessibility I can in this application.

That said, it **is** a work in progress.

For basic accessibility like contrast, magnification, motion reduction, etc. a long set
of custom accessibility features have already been added to a complete level and can be
enabled or disabled in the Settings pane.

There are currently several initial AccessKit based bindings for screen readers. This is
ultimately less than ideal, as the UI utilized in this application passes the support of
AccessKit, and in some platforms, like Linux, is difficult to explore with standard
accessibility tooling still. I have been planning a pure Odin bindings instead of going
to AccessKit through an Odin bindings to a C library with bindings to the Rust library.
This is a work in progress and will hopefully come forward in future updates as one of the
major missing features now. I am excited to update this with what my own framework for
screen reader support looks like in the future. In the meantime, minimal AccessKit support
and other accessibility features that are already native Odin (sometimes with some Julia)
is the foundation we have today.

<p align="right">(<a href="#readme-top">back to top</a>)</p>

### Q: What about localization?

Well, there is a basic localization system that all text in the application goes through,
stored in a static SQLite database, where the full-text search and similar features also
come from. This includes potential support for multiple textual editions of the texts
included in the application, potentially providing multiple texts for a single local, as
well as enabling multiple locales supported.

Unfortunately, there is currently no text for any language other than English. By default,
this is my own American English, but the public domain texts utilized are closer to the
English of the author or translator. Myself, I am unfortunately not multilingual and
cannot be very helpful in bringing the theoretical localization support into reality.

Following my above AI policy, I will not accept AI based translations.

All this said, the UI or even just platform support for localization selection has not
been implemented yet. The ideal would be to have this quite simple in settings and/or even
automatic OS based selection. If anyone wishes to find and/or provide adequate
translations without the use of AI, this would be a very valuable avenue to pursue in the
future. This will have to await popularity, I suppose.

<p align="right">(<a href="#readme-top">back to top</a>)</p>
