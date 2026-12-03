# Roadmap

This is a basic idea, and a work in progress. This will increasingly have ideas I have in
mind and some concept of when I want to look at doing them. Some things need to be put off
for later and not done immediately, but to really do what I want to do with this project,
there are some things that do need to start early.

## Current Backlog

- Full Terminal animation recorder method support
- Full Builder shape and transformation suite
- Builder recording support
- Improved accessibility system : Library, Sharing, Settings
- Additional accessibility support : Dynview
- Additional accessibility support : Builder
- Additional accessibility support : Terminal

-----------------

- v1 Logic/Tarski animations
- v1 Veblen
- v1 Scott
- v1 Burnside
- v1 Groups animations
- Euclid book 1 animations
- Proclus animations

-----------------

- Animation movement speed adjustments (linear vs exponential vs whatever)
- Runtime hardening
- Release validation

## v1

Core Content (>260 animations; 119 complete):

- [ ] Euclid Elements, Book 1 "the intro core, pythagorus" (85 animations; 38 complete)
  - [X] Definitions (31 animations)
  - [X] Postulates (5 animations)
  - [X] Common Notions (1 animation)
  - [ ] Propositions (48 animations)
    - [X] 1
    - [ ] 2-10
    - [ ] 11-20
    - [ ] 21-30
    - [ ] 31-40
    - [ ] 41-48
- [ ] Commentaries and Alternatives (>42 animations; 2 complete)
  - [ ] Proclus commentaries (>39 animations)
    - [X] Isosceles Triangle
    - [X] Scalene Triangle
    - [ ] Prop 2: C is on AB
    - [ ] Prop 2: Figure 1 (point A, line BC rising above;
     equilateral ABD drawn below BC, circle drawn on BC, BC=AB=AD=BD, finished)
    - [ ] Prop 2: Figure 2 (Same start fig1 but AB < BC)
    - [ ] Prop 2: Figure 3 (Same start fig1 but AB > BC)
    - [ ] Prop 3: (7 figures, animations tbd)
    - [ ] Prop 4: (1 figure, animations tbd)
    - [ ] Prop 5: (2 figures, animations tbd)
    - [ ] Prop 6: (2 figures, animations tbd)
    - [ ] Prop 7: (2 figures, animations tbd)
    - [ ] Prop 8: (3 figures, animations tbd)
    - [ ] Prop 9: (5 figures, animations tbd)
    - [ ] Prop 10: (1 figures, animations tbd)
    - [ ] Prop 11: (2 figures, animations tbd)
    - [ ] Prop 12: (? figures, animations tbd)
    - [ ] Prop 14: (2 figures, animations tbd)
    - [ ] Prop 15: (3 figures, animations tbd)
    - [ ] Prop 16: (2 figures, animations tbd)
    - [ ] More? (TBD)
  - [ ] Pythagorean Alternatives (3+ animations)
    - [ ] Schopenhauer's (basically a single square and
     2 rotated squares based on the internal crosses in the square: <|X|>)
    - [ ] Bhaskara II's proof
    - [ ] Xuan Tu
    - [ ] Others? -- TBD --
- [X] Hilbert, Chapter 1, "axioms" (54 animations; all complete)
  - [X] Section 1 (null animations)
  - [X] Section 2 (9 animations)
  - [X] Section 3 (6 animations)
  - [X] Section 4 (10 animations)
  - [X] Section 5 (2 animations)
  - [X] Section 6 (8 animations)
  - [X] Section 7 (17 animations)
  - [X] Section 8 (2 animations)
- [ ] Tarski Chap 1-5 Intro to Logic, geometry requirement
   (9+; 2 prelim complete, to be redone generally tho)
  - [X] And
  - [X] Not
  - [ ] Or
  - [ ] If
  - [ ] Iff
  - [ ] Existence
  - [ ] ForAll
  - [ ] Sets
- [ ] Tarski (39+ animations)
  - [ ] Between-ness
  - [ ] Axiom 1-4
  - [ ] Axiom 5,5_1
  - [ ] Axiom 6
  - [ ] Axiom 7,7_1-3
  - [ ] Axiom 8 (1,2,n)
  - [ ] Axiom 9 (0,1,n,2_1-2)
  - [ ] Axiom 10, 10_1-3
  - [ ] Axiom 11; As11
  - [ ] Axiom 12-19
  - [ ] Axiom 20, 20_1
  - [ ] Axiom 21-24
- [ ] Scott Analytic Geometry Chp 1 Point & Line Coordinates (tbd)
- [ ] Veblen Projective Geometry Chp 1 Axioms of Alignment (tbd)
- [ ] Burnside Chp 1-4, Permutations, groups, and subgroups (tbd)
- [ ] Algebraic groups (14+ animations; 7 complete)
  - [ ] Definitions (14 animations)
    - [X] $\mathbb{Z}_2$ (irregular poly reflecting about line; special case of $C_n$)
      - [X] Closure
      - [X] Identity
      - [X] Inverse
    - [X] $C_n$ (cyclic group of order $n$; writing a circle in unit dividing $2\pi$)
      - [X] Associativity
      - [X] Commutative (Abelian)
    - [ ] $D_n$ (dihedral, symmetry of shape with $n$ sides)
      - [ ] Non-Abelian
    - [ ] $(\mathbb{R}^2, +)$ (translation group -- moving shapes)
    - [ ] $SO(2)$ Group (special orthogonal group of 2D rotations --
     polygon rotating around another point)
    - [ ] $SE(2)$ Group (translation + rotations;
     orientation-preserving rigid motion; can match same-handedness but not reflected)
    - [ ] $O(2)$ Group (orthogonal group including reflection and
     infinite rotation fixed about center of polygon)
    - [ ] $E(2)$ Group (euclidean symmetry group of 2D plane --
     polygons translating/rotating/reflecting around another point)
- [X] Curves (18+ animations)
  - [X] Circle
  - [X] Ellipse
  - [X] Parabola
  - [X] Hyperbola
  - [X] Cycloid
  - [X] Curtate Cycloid
  - [X] Prolate Cycloid
  - [X] Cardioid
  - [X] Limacon
  - [X] Dimpled Limacon
  - [X] Convex Limacon
  - [X] Deltoid
  - [X] Astroid
  - [X] 5-Hypocycloid
  - [X] 11⁄2-Hypocycloid
  - [X] Nephroid
  - [X] 3-Dimple Epitrochoid
  - [X] 5-Point Hypotrochoid

General features:

- [X] Windows, MacOS, Linux support
- [X] CMake & Julia make script with static analysis report and testing options
- [X] Primitives / Shape System
  - [X] Sparse simple animation-lifetime component system
  - [X] Pen
  - [X] Compass
  - [X] Point
  - [X] Line
  - [X] Circle
  - [X] Filled Circle
  - [X] Polygons (Triangle, Square, Pentagon)
  - [X] Label
  - [X] Cycloids and Cycloid Tool
  - [X] Trochoids and Trochoid Tool
  - [X] Lenses & Lunes
- [X] Basic, layered particle system
  - [X] Dust
  - [X] Embers
  - [X] Flickers
  - [X] Updated with burning trails
  - [X] UI Dust system
- [X] Comprehensive Odin-Julia Bridge interface between the two languages
- [X] Basic state-machine supported julia animations structure
- [X] Initial library of standard animations for drawing primitives
- [X] Restart and Pause functionality
- [X] GIF Saving
- [X] Initial Settings panel
- [X] Initial basic SIMD and performance tweaks
- [X] UUID animation handles
- [X] Improved UI layout system
- [X] Improved hybrid immediate mode, block-based view text rendering
- [X] Standard group-focused transformation animations for complex shapes
  - [X] Translation
  - [X] Rotation
  - [X] Reflection
  - [X] Basic group transformation animation hooks for REPL
- [X] View text more advanced layout engine
- [X] Continued view text support for colors, shape fill, etc.
- [X] Basic LaTeX type rendering support
  - [X] LaTeX to unicode base
  - [X] Superscript
  - [X] Subscript
  - [X] Fractions
  - [X] Dynamic sized brackets
  - [X] Matrices
  - [X] Sums, Products, Integrals
  - [X] More advanced math layouts and features
  - [X] Basic document mode formatting
- [X] Naive spatial-aware shape drawing
- [X] Improved pen clipping through 3D polygons
- [X] Resizable layout via Splitters
- [X] Window sizing and portrait
- [X] SDL3 Migration
- [X] Drawing Sounds
- [X] Comprehensive mouse/keyboard focus system
- [X] Improved input after full input system migration (IME, etc.)
- [X] Fast-forward option
- [X] Authored completed forms
- [X] PNG Saving
- [X] Dedicated Odin animation motion system
- [X] Sqlite backend
  - [X] Initial creation and access
  - [X] Full-text search tables
  - [X] Initial spellcheck suggestions
  - [X] Animation catalog manifest tables
  - [X] Localization tables
  - [X] Basic initial user settings structure
  - [X] Persistent REPL history
  - [X] Collections
    - [X] Initial bookmarks/favorites type collection
    - [X] Favorites/Collection organization
    - [X] Custom naming in collections
    - [X] Multiple custom collections
    - [X] Custom notes in collections
    - [X] Sharing custom collections via import/export files
- [ ] Terminal / REPL
  - [X] Basic setup and availability
  - [X] Basic help feature
  - [X] Basic input tab completion support, including unicode characters & function names
  - [X] Basic clipboard support
  - [X] Initial primitive drawing animation hooks
  - [X] Improved console-like REPL
  - [X] Terminal support with initial round of Kitty, Sixel, iterm2, etc. support
  - [X] Julia syntax highlighting
  - [X] History explorer, Julia-familiar
  - [X] Complete Terminal shape suite
  - [X] REPL-focused exercises
  - [X] Initial Builder interface (point, line, circle drawing)
  - [X] Initial Terminal animation recorder w/ playback & save (e.g. start_recording! ...
     end_recording! ... replay_recording!)
  - [ ] Full Terminal animation recorder method support
  - [ ] Full Builder shape and transformation suite
  - [ ] Builder recording support
- [ ] Accessibility Support
  - [X] Basic initial accesibility support
  - [X] Reduced motion support
  - [X] High contrast mode
  - [X] Large text support
  - [X] Animation monochrome and scaling support
  - [X] Opt-in mouse-hover keyboard focus for controls
  - [X] Interface/control size scaling support
  - [X] Mouse/cursor -following magnifier
  - [X] Independent particle-effects switch
  - [X] Open subsequent animations at their completed figure
  - [ ] Improved accessibility system : Library, Sharing, Settings
  - [ ] Additional accessibility support : Dynview
  - [ ] Additional accessibility support : Builder
  - [ ] Additional accessibility support : Terminal
  - [ ] Input caret handles (maybe; maybe v2... tbd)

Final tasks:

- [X] Generated Code Wiki
- [X] Final optimizations
  - [X] Dedicated Julia thread for Julia module isolation
  - [X] Julia Actor Model infrastructure
  - [X] Basic worker threadpool optimizations
  - [X] Julia sysimage compilation and support
  - [X] Isolate SQLite persistence module
  - [X] Julia thread mailboxes optimizations & cleaning
- [ ] Render polishes
  - [X] Shader-based particle drawing
  - [X] PIC dust particle physics
  - [X] FreeType/Harfbuzz font rendering
  - [X] Core expand/collapse animations
  - [X] UI Shadows
  - [X] Major view text animations
  - [ ] Animation movement speed adjustments (linear vs exponential vs whatever)
  - [ ] Extended overall look/feel animations
- [ ] Semantic trace and deterministic animation test harness (default off)
  - [X] JSONL event tracing with runtime, animation, geometry, tool, and particle schemas
  - [X] Deterministic checkpoint snapshots and stable run/step identity
  - [X] Headless harness with stable-UUID scenario selection and Julia assertions
  - [ ] Expanded and determinitive scenario definitions
  - [ ] Declarative scenario expectation manifests and semantic regression suite
  - [ ] Running-app end-to-end harness
- [ ] Runtime hardening
  - [ ] Julia/Odin boundary ownership and lifecycle audit
  - [ ] Bridge ABI validation and malformed-input tests
  - [ ] Shutdown, reload, cancellation, and failure-path coverage
  - [ ] Performance budgets
- [ ] Release validation
  - [ ] Rendering and animation regression test suite
  - [ ] Complete standard integration and e2e test suite
  - [ ] User-facing error and recovery review
  - [ ] Dependency, license, and runtime-closure audit
- [ ] Surface cleanup
  - [ ] Freeze and document supported Julia APIs
  - [ ] Remove dead APIs, debug paths, compatibility code, and unused assets
- [ ] Final editing and review (2-3 weeks)
  - [ ] Principal code review against documented architecture and standards
  - [ ] Final Terminal user-command interface review
  - [ ] Animation and content editing
  - [ ] Resolve review findings
- [ ] Package construction
  - [ ] Linux
  - [ ] Windows
  - [ ] MacOS
  - [ ] CI Builds

## v2

Content (24+ animations):

- Euclid Elements, Book 2 "the algebra book" (16 animations)
  - Definitions (2 animations)
  - Propositions (14 animations)
    - 1-5
    - 6-10
    - 11-14
- Euclid's Data
- Tarski Intro to Logic 6, Deductive Systems
- Scott 2-3, Infinity Transformation & Figured of 4 elements
- Veblen Analysis Situs 1-2 initial topology
- Veblen Projective Geom 2-4, Projection, Harmonic Sets, & Projectivities
- Āryabhaṭīya Ganita-pada, The Pure Math Chapter
- Burnside 5-8, Composition, automorphisms, abelian groups, and prime-power groups
- Groups (8+ animations)
  - Klein 4 Group
  - Frieze groups
  - $Sim(2)$ (same as $E(2)$ but with scaling as well)
  - $Aff(2)$ ($Sim(2)$ with shearing added)
  - Circle group $S^1$ (point of a circle rotating around said circle)
  - $\mathbb{R}/\mathbb{Z}$ (coil going up, animating on each full circle)
  - Free group $F_2$ from figure-8 (walking a cayley tree)
  - $(\pi_1(R_n)\cong F_n)$ Free group $F_n$ via the rose $R_n$ (draw roses of size $n_a$;
   where for $m$ passes $n_a$ varies constantly +1 for each $a\in \{1, ..., m\}$,
   line disintegrating as drawing with new effect)
- More curves (?)

Core Features:

- More primitives
  - gnomons
  - strings--small connectors
  - curve candidates: strophoid, spiral, leminiscate,
    tratrix and catenary, concoids, cissoids, pedals, negative pedals, glissettes,
    evolutes and involutes, inversions, caustics
- Limited lifetime line/arc segments--disintegrate after drawing
- Optional completed checkboxes in tree
- Search history and auto-completion feature
- Animation view history
- Most viewed (dynamic; non-mutable)
- Most recent (dynamic; non-mutable)
- More LaTeX support
- Highlight drawn shape from clicking label in view text area
- Additional REPL drawing methods
- Retained Terminals (runtime-only, as children in the trees of Terminal
  that can be navigated away from and returned to with persisted internal state;
  exit cleans REPL state and removes from tree)
- Ip-2-ip sharing protocol
- Transformations
  - Scaling
  - Shearing
  - Curve transformations (e.g. 3D rotations)
- Smart history stuff

## Brainstorming

### v3

- Euclid Elements, Book 3 "about circles"
  - Definitions
  - Propositions (37)
- Euclid Phaenomena
- Archimedes On Spirals
- Āryabhaṭīya Gola-pada, The Celestial Sphere
- Tarski Logic 7-10, The Meta-Theory, Consistency, and Completeness
- Scott 4-5, Duality, Properties of curves
- Veblen Projective Geom 5-6, Conics, Pascal's Theorem, & Polarity
- Burnside 9-12, Sylow theory and permutation representations
- More group theory
  - $U(1)$ (show points on a polygon all at different distance from center,
   spinning individually around individual circles, one at a time, dynamically)
  - $\mathbb{C}^{\times}$ (literally drawing a spiral)
  - $\mathbb{Z}^2$ (pen dragging, drawing out a grid of points regularly spaced)
  - $T$ (pac-man wrap around the surface, drawing line at an irrational
   angle like sqrt(2) and will cover it all)
  - Wallpaper groups (repeating drawings)
  - $PSL(2, R)$ (Polygon can be transformed by never crosses below a boundary)
  - $PGL(2, C)$ (animated advanced transformation; changes center and
   radius because transformation preserves circles)
- More curves (?)


- Complex numbers support handling
- More primitives (spirals)
- Scaled Cartesian coordinate system
- Interactive mode animations w/ per-animation settings

### v4

- Euclid Elements, Book 4 "regular polygons related to circles"
  - Definitions
  - Propositions (16)
- Euclid Optics 1-30, cones and perspective
- Apollonius Conics 1 (part), conic slices
- Bhāskara II - Līlāvatī
- Hilbert chap 3,4, Proportion and Plane areas; rings
- Descartes Geometry
- Scott 6-8, Metric curves, unicursal curves
- Veblen Projective Geom 7-8, Coordinate Algebras & Analytic Projectivities
- Burnside 13-16, Linear representations and characters
- Wedderburn On Hypercomplex Numbers (matrices, rings)
- More curves (?)

- Scaled polynomial section drawing
- Maybe a server with downloadable content?

### v5

- Euclid Elements, Book 5 "proportion and magnitude"
  - Definitions
  - Propositions (25)
- Euclid Optics 31-58, irrors, reflections, etc
- Apollonius 1-2 (parts), symptoma
- Bhāskara II - Bījagaṇita
- Hilbert chap 5,6,7, Desargue, Pascal, Constructions; fields
- Scott 9-10, Cross-ratio, homography, involution, projection/linear transformation,
  invariants/covariants
- Veblen Projective Geom 9-11, Affine, Euclidean, & Inversion Geometries
- Burnside 17-20, Invariants, graphical realizations, and congruence groups
- Dickson Linear Algebras (linear algebra, fields)
- Galois would be cool?

### v6

- Euclid Elements, Book 6 "similar figures and scaling"
- Euclid Divisions
- Apollonius 2 (part), Asymptotes & Tangents
- Archimedes (sand reckoner, on equilibrium of planes, on floating bodies)
- Veblen Analysis Situs 3-5, Topology Masterclass
- Scott 11-12, Correspondence, Absolute
- Veblen Projective Geom 2 ch1, Foundations & The Principle of Invariance
- Category theory with Eilenberg/MacLane? (additional theory/meta-theory perspective)
- Somerville (intro Connexion; introducing science alongside Archimedes) ?

### v7

- Euclid Elements, Book 7 "number theory"
- Apollonius Conics 3 foci and intersecting chords
- Ptolemy start (solidifying connection to astronomy)
- Āryabhaṭīya Kuttaka
- Sūrya-siddhānta
- Bhāskara II - Golādhyāya
- Veblen Projective Geom 2 ch 2, Elementary Theorems on Order
- Sommerville (Connexion; continued science)
- more Eilenberg/Maclane ?
- Benjamin Banneker? (a view of application via the almanack)

### v8

- Euclid Elements, Book 8 "geometric sequences"
- Apollonius Conics 4, intersecting conics
- Ptolemy ?
- Veblen Projective Geom 2 ch3, The Affine Group in the Plane
- Eilenberg/Maclane?
- Elbert Frank Cox?

### v9

- Euclid Elements, Book 9 "infinite primes, etc"
- Apollonius Conics 5, maxima, minima, normal lines
- Veblen Projective Geom 2 ch 4, Euclidean Plane Geometry
- Diophantus?

### v10

- Euclid Elements, Book 10 "commensurabilty"
- Apolloinus Conics 6, conic similarities
- Al-kwarizmi old algebra?
- Veblen Projective Geom 2 ch 5, Ordinal and Metric Properties of Conics

### v11

- Euclid Elements, Book 11 "initial solid geometry"
- Apollonius Conics 7, conjugate diameters and curvilinear proportions
- Copernicus De revolutinibus orbium coelestium (1543)
- Veblen Projective Geom 2 ch 6, Inversion Geometry and Related Topics

### v12

- Euclid Elements, Book 12 "solid areas and volumes"
- Archimedes (On sphere and cylinder)
- Veblen Projective Geom 2 ch7, Affine and Euclidean Geometry of Three Dimensions

### v13

- Euclid Elements, Book 13 "platonic solids"
- Start pappus?
- Kepler Mysterium Cosmographicum?
- Veblen Projective Geom 2 ch 8, Non-Euclidean Geometries (Hyperbolic & Elliptic)
- Somerville Mechanism?

-----------------

## Proposed books to include

This is a list of proposed books/papers proposed to at least evaluate, if not include
eventually.

- Euclid Elements 13 books
- Euclid Data
- Euclid On Divisions
- Euclid Phaenomena
- Euclid Optics
- Proclus's Commentaries on Book 1
- Archimedes (collection)
- Apollonius Conics
- Ptolemy
- Diophantus maybe
- Pappus
- Āryabhaṭīya
- Bhāskara II
- Sūrya-siddhānta
- Hilbert's Foundations of Geometry
- Tarski's Introduction to Logic
- Tarski's Geometry axioms
- Charlotte Scott - Analytical Geometry
- Veblen - Projective Geometry (volume 1 and 2)
- Veblen - Analysis Situs (Topology)
- Burnside - Theory of groups of finite order
- Descartes - Geometry
- Wedderburn - On Hypercomplex Numbers
- Dickson Linear Algebras
- something galois
- Category theory with Eilenberg/MacLane
- Mary Somerville Connexion
- Mary Somerville Mechanism
- Benjamin Banneker
- Elbert Frank Cox
- Al-kwarizmi
- Copernicus De revolutinibus orbium coelestium
- Kepler Mysterium Cosmographicum

- Various pythagorean alternatives (not a book/paper, but collected from many)
- Various groups (not book/paper, selected for interest)
- Various curves (not book/paper, selected for interest)
