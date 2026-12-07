using OdinJuliaAnalysis

Base.include(@__MODULE__, joinpath(@__DIR__, "build_config.jl"))
Base.include(@__MODULE__, joinpath(@__DIR__, "sdl_boundary_analysis.jl"))
Base.include(@__MODULE__, joinpath(@__DIR__, "sqlite_cases.jl"))
using .EuclidBuildConfiguration: native_linker_flags

const RepositoryRoot = normpath(joinpath(@__DIR__, ".."))
const JuliaProject = joinpath(RepositoryRoot, "src", "julia")
const AnalyzerRoot = dirname(dirname(pathof(OdinJuliaAnalysis)))
const BaseSettings = Base.include(
    @__MODULE__, joinpath(AnalyzerRoot, "settings.jl"))

JuliaProject in LOAD_PATH || pushfirst!(LOAD_PATH, JuliaProject)

module EuclidAnalysisRoots

const JuliaRoot = normpath(joinpath(@__DIR__, "..", "src", "julia"))

Base.include(@__MODULE__, joinpath(JuliaRoot, "odin-julia-bridge.jl"))
Base.include(@__MODULE__, joinpath(JuliaRoot, "latex.jl"))

end

const DefaultExcludes = [
    "tools/analysis",
    "libs/julia/bindings",
]
const AllExcludes = [
    "tools/analysis",
]

const RuleResponses = Dict(
    "SQL-KEYWORD-CASING" => Fail,
    "SQL-SEMICOLON" => Fail,
    "SQL-NUMBERED-BINDS" => Fail,
    "SQL-EXPLICIT-AS" => Fail,
    "SQL-PROJECTION-WILDCARD" => Fail,
    "SQL-COMMA-JOIN" => Fail,
    "DUPLICATE-CODE-POLICY-DRIFT" => Fail,
    "FUNCTION-METRIC-POLICY-DRIFT" => Fail,
    "NAMING-POLICY-DRIFT" => Fail,
    "CALL-ROOT-POLICY-DRIFT" => Fail,
    "IMPORT-POLICY-DRIFT" => Fail,
    "EUCLID-SDL-BOUNDARY" => Fail,
    "ARCHITECTURE-FORBIDDEN-DEPENDENCY" => Fail,
    "ARCHITECTURE-DEPENDENCY-CYCLE" => Fail,
    "ODIN-UNRESOLVED-INTERNAL-IMPORT" => Report,
    "COMMON-LINE-90" => Fail,
    "COMMON-LINE-100" => Fail,
    "COMMON-LINE-120" => Fail,
    "COMMON-NO-TABS" => Fail,
    "JULIA-BROAD-CATCH" => Warn,
    "JULIA-SYNTAX" => Fail,
    "JULIA-CLOSING-PAREN-PLACEMENT" => Fail,
    "JULIA-JET-POSSIBLE-ERROR" => Fail,
    "JULIA-NAMING" => Warn,
    "JULIA-NONCONST-GLOBAL" => Fail,
    "JULIA-DECLARATION-ORDER" => Fail,
    "JULIA-RETURN-TUPLE" => Fail,
    "JULIA-PARAMETERS-FAIL" => Fail,
    "JULIA-FUNCTION-LINES-REPORT" => Fail,
    "JULIA-FUNCTION-LINES-WARN" => Fail,
    "JULIA-FUNCTION-LINES-FAIL" => Fail,
    "JULIA-CYCLOMATIC-REPORT" => Fail,
    "JULIA-CYCLOMATIC-WARN" => Fail,
    "JULIA-CYCLOMATIC-FAIL" => Fail,
    "ODIN-SYNTAX" => Fail,
    "ODIN-BUILD-FAILED" => Fail,
    "ODIN-CLOSING-PAREN-PLACEMENT" => Fail,
    "ODIN-DECLARATION-COLON-SPACING" => Fail,
    "ODIN-EQUALS-SPACING" => Fail,
    "ODIN-INFERRED-DECLARATION-SPACING" => Fail,
    "ODIN-CONSTANT-DECLARATION-SPACING" => Fail,
    "ODIN-SINGLE-LINE-CONTROL-BODY" => Fail,
    "ODIN-DO-CONTROL-BODY" => Fail,
    "ODIN-CASE-BODY-PLACEMENT" => Fail,
    "ODIN-NAMED-INITIALIZER-LAYOUT" => Fail,
    "ODIN-STRUCT-INITIALIZER-NAMED-FIELDS" => Fail,
    "ODIN-COMPOUND-LITERAL-DECLARATION" => Fail,
    "ODIN-NAMING" => Warn,
    "ODIN-NONCONST-GLOBAL" => Warn,
    "ODIN-DECLARATION-ORDER" => Fail,
    "ODIN-RETURN-TUPLE" => Fail,
    "ODIN-PARAMETERS-WARN" => Warn,
    "ODIN-PARAMETERS-FAIL" => Fail,
    "ODIN-FUNCTION-LINES-REPORT" => Fail,
    "ODIN-FUNCTION-LINES-WARN" => Fail,
    "ODIN-FUNCTION-LINES-FAIL" => Fail,
    "ODIN-CYCLOMATIC-REPORT" => Fail,
    "ODIN-CYCLOMATIC-WARN" => Fail,
    "ODIN-CYCLOMATIC-FAIL" => Fail,
    "ODIN-ALLOCATION-IMPLICIT" => Fail,
    "ODIN-ALLOCATION-UNKNOWN" => Fail,
    "ODIN-ALLOCATION-CONTEXT" => Warn,
    "ODIN-ALLOCATION-HEAP" => Warn,
    "ODIN-ALLOCATION-ARENA" => Warn,
    "ODIN-ALLOCATION-HIDDEN" => Warn,
    "ODIN-ALLOCATION-POLICY-DRIFT" => Fail,
    "REVIEWED-DIAGNOSTIC-POLICY-DRIFT" => Fail,
    "JULIA-DOC-MISSING" => Fail,
    "ODIN-DOC-MISSING" => Fail)

const DisabledRules = ("JULIA-UNRESOLVED-INTERNAL-IMPORT",)

const AnimationLoopReason =
    "Animation state-machine loops enumerate every construction step in play order."

# Columns: id, path, procedure, operation, target, minimum, maximum, reason.
const CustomTestAllocationReviews = [
    ("test-collection-name-pool-exhaustion", "src/collections/storage_failure_test.odin",
        "collections_test_exhaust_name_storage", "make", "[]u8", 1, 1,
        "The caller frees all ballast before restoring backing growth and destroying the Set."),
    ("test-core-arena-owner-growth-buffer", "src/core/storage/arena_owner_test.odin",
        "storage_test_arena_owner_reset_releases_growth_blocks", "make", "[]u8", 1, 1,
        "Arena-backed test payload is invalidated by reset and released by destroy."),
    ("test-core-arena-owner-destroy-buffer", "src/core/storage/arena_owner_test.odin",
        "storage_test_arena_owner_destroy_preserves_diagnostics", "make", "[]u8", 1, 1,
        "Arena-backed test payload is released by the owner destruction under test."),
    ("test-tlsf-owner-churn-buffers", "src/core/storage/tlsf_owner_test.odin",
        "storage_test_tlsf_owner_reuses_freed_blocks", "make", "[]u8", 2, 2,
        "TLSF allocations are freed within each test iteration and the owner is destroyed."),
    ("test-tlsf-owner-resize-buffer", "src/core/storage/tlsf_owner_test.odin",
        "storage_test_tlsf_owner_resize_is_failure_atomic", "make", "[]u8", 1, 1,
        "The resized TLSF allocation is freed before its owner is destroyed."),
    ("test-tlsf-owner-failed-resize-buffer", "src/core/storage/tlsf_owner_test.odin",
        "storage_test_tlsf_owner_failed_resize_keeps_old_allocation",
        "make", "[]u8", 1, 1,
        "The preserved original TLSF allocation is freed before owner destruction."),
    ("test-tlsf-owner-growth-recovery-buffer", "src/core/storage/tlsf_owner_test.odin",
        "storage_test_tlsf_owner_metadata_failure_keeps_committed_pool",
        "make", "[]u8", 1, 1,
        "The recovery allocation is freed before the TLSF owner releases its backing."),
    ("test-evidence-allocation-baseline-buffer",
        "src/evidence/allocation/allocation_test.odin",
        "allocation_test_baseline_restoration", "make", "[]byte", 1, 1,
        "Bounded test allocation is deleted before the tracked domain is destroyed."),
    ("test-view-font-preparation-arena-pages", "src/view/font/font_test.odin",
        "view_test_preparation_arena_reuses_committed_pages", "make", "[]u8", 2, 2,
        "Bounded buffers verify preparation-arena reuse before explicit destruction.")]

"""Build reviewed records for custom-allocator test fixtures."""
function custom_test_allocation_reviews()
    return [ReviewedAllocationPolicy(
        id, path, procedure, :custom, reason;
        operation=operation,
        target=target,
        allocator_source="allocator",
        certainty=:definite,
        response=Ignore,
        minimum_matches=minimum,
        maximum_matches=maximum)
        for (id, path, procedure, operation, target, minimum, maximum, reason) in
            CustomTestAllocationReviews]
end

"""Review exact native-validator allocations retained by the single-request arena."""
function sqlite_validator_allocation_reviews()
    sites = [
        ("binds.odin", "decode_blob", "make", "[]u8", 1,
            "Decoded bytes are bounded by the request and copied by SQLite's transient binding."),
        ("binds.odin", "statement_slots", "make", "map[int]bool", 1,
            "Native-slot reconciliation retains only request-bounded parameter identities."),
        ("main.odin", "make_failure", "new", "Failure", 1,
            "Copied native diagnostics must survive statement finalization and connection cleanup."),
        ("main.odin", "run_step", "make", "map[int]bool", 1,
            "Used-slot evidence spans all native statements in one bounded source step."),
        ("main.odin", "initial_result", "make", "[]string", 1,
            "The two-entry provider capability snapshot remains live through JSON serialization."),
        ("main.odin", "initial_result", "make", "[]Step_Result", 1,
            "Result slots are bounded by MAX_STEPS and retain every requested identity."),
        ("main.odin", "read_request", "make", "[]u8", 1,
            "The MAX_REQUEST_BYTES plus one-byte buffer detects oversized input before decoding."),
        ("protocol.odin", "valid_request", "make", "map[string]bool", 1,
            "Duplicate step IDs are checked within the bounded request."),
        ("protocol.odin", "valid_request", "make", "map[int]bool", 1,
            "Duplicate binding slots are checked within each bounded request step."),
    ]
    return [ReviewedAllocationPolicy(
        "sqlite-validator-$procedure-$target", "tools/sqlite_validator/$file",
        procedure, :custom,
        reason * " The request arena is destroyed by main after response serialization, including protocol failures.";
        operation=operation, target=target, allocator_source="allocator",
        certainty=:definite, response=Ignore,
        minimum_matches=count, maximum_matches=count)
        for (file, procedure, operation, target, count, reason) in sites]
end

# Modules whose exported `loop` drives one animation as a flat step sequence.
const AnimationLoopFiles = [
    "src/content/algebra/groups/C_n.jl",
    "src/content/algebra/groups/C_n_abelian.jl",
    "src/content/algebra/groups/C_n_associative.jl",
    "src/content/algebra/groups/z_2.jl",
    "src/content/algebra/groups/z_2_closure.jl",
    "src/content/algebra/groups/z_2_identity.jl",
    "src/content/algebra/groups/z_2_inverse.jl",
    "src/content/curves/cardioid.jl",
    "src/content/curves/circle.jl",
    "src/content/curves/convex_limacon.jl",
    "src/content/curves/cycloid.jl",
    "src/content/curves/curtate_cycloid.jl",
    "src/content/curves/prolate_cycloid.jl",
    "src/content/curves/dimpled_limacon.jl",
    "src/content/curves/ellipse.jl",
    "src/content/curves/limacon.jl",
    "src/content/curves/deltoid.jl",
    "src/content/curves/astroid.jl",
    "src/content/curves/five_hypocycloid.jl",
    "src/content/curves/eleven_half_hypocycloid.jl",
    "src/content/curves/nephroid.jl",
    "src/content/curves/three_dimple_epitrochoid.jl",
    "src/content/curves/five_point_hypotrochoid.jl",
    "src/content/curves/parabola.jl",
    "src/content/curves/hyperbola.jl",
    "src/content/elements/book1/commonnotions.jl",
    "src/content/elements/book1/def_001_point.jl",
    "src/content/elements/book1/def_002_line.jl",
    "src/content/elements/book1/def_003_linextrem.jl",
    "src/content/elements/book1/def_004_straightline.jl",
    "src/content/elements/book1/def_005_surface.jl",
    "src/content/elements/book1/def_006_surfextrem.jl",
    "src/content/elements/book1/def_007_planesurface.jl",
    "src/content/elements/book1/def_008_angle.jl",
    "src/content/elements/book1/def_010_perpendicular.jl",
    "src/content/elements/book1/def_011_obtuseangle.jl",
    "src/content/elements/book1/def_012_acuteangle.jl",
    "src/content/elements/book1/def_013_boundary.jl",
    "src/content/elements/book1/def_014_figure.jl",
    "src/content/elements/book1/def_015_circle.jl",
    "src/content/elements/book1/def_017_diameter.jl",
    "src/content/elements/book1/def_018_semicircle.jl",
    "src/content/elements/book1/def_019a_trilateral.jl",
    "src/content/elements/book1/def_019b_quadrilateral.jl",
    "src/content/elements/book1/def_019c_multilateral.jl",
    "src/content/elements/book1/def_020a_equilateral.jl",
    "src/content/elements/book1/def_020b_isosceles.jl",
    "src/content/elements/book1/def_020c_scalene.jl",
    "src/content/elements/book1/def_021a_righttriangle.jl",
    "src/content/elements/book1/def_021b_obtusetriangle.jl",
    "src/content/elements/book1/def_021c_acutetriangle.jl",
    "src/content/elements/book1/def_022a_square.jl",
    "src/content/elements/book1/def_022b_oblong.jl",
    "src/content/elements/book1/def_022c_rhombus.jl",
    "src/content/elements/book1/def_022d_rhomboid.jl",
    "src/content/elements/book1/def_022d_trapezia.jl",
    "src/content/elements/book1/def_023_parallel.jl",
    "src/content/elements/book1/post_01_drawline.jl",
    "src/content/elements/book1/post_02_finiteline.jl",
    "src/content/elements/book1/post_03_drawcircle.jl",
    "src/content/elements/book1/post_04_equalright.jl",
    "src/content/elements/book1/post_05_nonparallel.jl",
    "src/content/elements/book1/prop_01.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_I1.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_I2.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_I3.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_I4.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_I5.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_I6.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_I7.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_II1.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_II2.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_II3.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_II4.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_II5.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_III1.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_IV1.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_IV2.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_IV3.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_IV4.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_IV5.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_IV6.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_V.jl",
    "src/content/hilbert/1.fivegroupsaxioms/axiom_completeness.jl",
    "src/content/hilbert/1.fivegroupsaxioms/def_angle.jl",
    "src/content/hilbert/1.fivegroupsaxioms/def_circle.jl",
    "src/content/hilbert/1.fivegroupsaxioms/def_congruent_angles.jl",
    "src/content/hilbert/1.fivegroupsaxioms/def_congruent_triangles.jl",
    "src/content/hilbert/1.fivegroupsaxioms/def_figure.jl",
    "src/content/hilbert/1.fivegroupsaxioms/def_halfrays.jl",
    "src/content/hilbert/1.fivegroupsaxioms/def_polygon.jl",
    "src/content/hilbert/1.fivegroupsaxioms/def_segments.jl",
    "src/content/hilbert/1.fivegroupsaxioms/def_sideofline.jl",
    "src/content/hilbert/1.fivegroupsaxioms/def_supplementary_angles.jl",
    "src/content/hilbert/1.fivegroupsaxioms/def_triangle_angle.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_1.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_10.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_11.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_12.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_13.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_14.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_15.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_16.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_17.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_18.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_19.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_2.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_20.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_3.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_4.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_5.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_6.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_7.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_8.jl",
    "src/content/hilbert/1.fivegroupsaxioms/theorem_9.jl",
    "src/content/proclus/proclus_01_isosceles.jl",
    "src/content/proclus/proclus_02_scalene.jl",
]

"""Construct the rule settings to utilize for the analysis and report"""
function euclid_rule_settings()
    settings = [
        RuleSetting(
            setting.rule_id,
            setting.enabled && setting.rule_id ∉ DisabledRules,
            get(RuleResponses, setting.rule_id, Report))
        for setting in BaseSettings.rules
    ]
    push!(settings, RuleSetting(
        SDL_BOUNDARY_RULE, true, get(RuleResponses, SDL_BOUNDARY_RULE, Report)))
    return settings
end

"""Construct one ignored Odin naming policy with exact drift bounds."""
function euclid_odin_naming_policy(id, path, kind, name, reason)
    return ReviewedNamingPolicy(
        id, path, :odin, kind, name, reason; response=Ignore)
end

"""Return exact reviewed naming exceptions for intentional public API spellings."""
function euclid_reviewed_naming_policies()
    policy = euclid_odin_naming_policy
    return ReviewedNamingPolicy[
        policy("rgba8-channel-width-name", "src/core/color/color.odin", :type,
            "Color_RGBA8", "Type names RGBA channel order and eight-bit width."),
        ReviewedNamingPolicy(
            "terminal-state-pointer-binding", "src/julia/euclidrepl.jl",
            :julia, :constant, "state_ptr",
            "Terminal user code retains the documented lowercase state_ptr binding.";
            response=Ignore),
    ]
end

"""Return naming settings that permit Julia constructors to match their type names."""
function euclid_naming_settings()
    conventions = [
        convention.language == :julia && convention.kind == :function ?
            NamingConvention(
                :julia, :function, convention.casing;
                allow_leading_underscore=convention.allow_leading_underscore,
                allow_trailing_bang=convention.allow_trailing_bang,
                allow_constructor_names=true) :
            convention
        for convention in default_naming_settings().conventions
    ]
    return NamingSettings(conventions, euclid_reviewed_naming_policies())
end

const ViewSubstratePaths = [
    "src/view/font",
    "src/view/input",
    "src/view/content",
    "src/view/presentation/importer",
    "src/view/presentation/source",
    "src/view/world/model",
    "src/view/world/projection",
    "src/view/ui/model",
    "src/view/ui/text",
    "src/view/ui/theme",
    "src/view/ui/widgets",
    "src/view/ui/semantics",
    "src/view/ui/layout",
    "src/view/capture/model",
    "src/view/preferences/model",
    "src/view/telemetry/model",
    "src/view/messages/model",
    "src/view/simulation/model",
    "src/view/native",
    "src/view/terminal/model",
]

"""Enforce application composition, coordinator, and substrate dependency direction."""
function euclid_architecture_settings()
    return ArchitectureSettings(
        [
            ArchitectureLayer("substrate", [
                ".",
                "src/bridge/model",
                "src/bridge/presentation",
                "src/bridge/transport",
                "src/bridge/animation",
                "src/core/animation",
                "src/core/color",
                "src/core/content",
                "src/core/geometry",
                "src/core/protocol",
                "src/core/storage",
                "src/core/text",
                "src/settings",
                "src/persistence",
                ViewSubstratePaths...,
            ]),
            ArchitectureLayer("composition", ["src/core"            ]),
            ArchitectureLayer("coordinator", [
                "src/app",
                "src/main.odin", "src/main_test.odin",
                "src/harness",
                "src/bridge",
                "src/view",
            ]),
        ],
        [
            ArchitectureDependency("substrate", "substrate"),
            ArchitectureDependency("composition", "substrate"),
            ArchitectureDependency("coordinator", "substrate"),
            ArchitectureDependency("coordinator", "composition"),
        ])
end

"""Add reviewed animation complexity exceptions to the reviews list."""
function add_animation_reviews!(reviews)
    path = "src/content/nullanimation.jl"
    push!(reviews, ReviewedComplexity(
        "nullanimation-initialize-lines:$path", path, :julia,
        "initialize", :executable_lines, AnimationLoopReason;
        response=Ignore, minimum_matches=0))
    push!(reviews, ReviewedComplexity(
        "nullanimation-draw-line-lines:$path", path, :julia,
        "draw_line", :executable_lines, AnimationLoopReason;
        response=Ignore, minimum_matches=0))
    reviews
end

"""Review failure-test allocator callback signatures required by the Odin ABI."""
function add_allocator_callback_reviews!(reviews)
    push!(reviews, ReviewedComplexity(
        "test-content-scratch-allocator-parameters",
        "src/view/content/scratch_test.odin",
        :odin,
        "content_test_scratch_allocator",
        :parameters,
        "The test scratch allocator wrapper preserves Odin's required seven-parameter allocator callback signature.";
        response=Ignore))
    push!(reviews, ReviewedComplexity(
        "test-bounded-builder-allocator-parameters",
        "src/core/storage/bounded_builder_test.odin",
        :odin,
        "bounded_builder_test_allocator_proc",
        :parameters,
        "The test allocator implements the required seven-parameter allocator ABI.";
        response=Ignore))
    push!(reviews, ReviewedComplexity(
        "test-shaped-builder-allocator-parameters",
        "src/dynview/math/storage_test.odin",
        :odin,
        "shaped_builder_test_allocator_proc",
        :parameters,
        "The test allocator implements the required seven-parameter allocator ABI.";
        response=Ignore))
    push!(reviews, ReviewedComplexity(
        "test-document-store-allocator-parameters",
        "src/dynview/core/document_store_test.odin",
        :odin,
        "document_store_test_allocator_proc",
        :parameters,
        "The test allocator implements the required seven-parameter allocator ABI.";
        response=Ignore))
    add_tlsf_owner_callback_reviews!(reviews)
end

"""Review the TLSF allocation callbacks against Odin's required allocator ABI."""
function add_tlsf_owner_callback_reviews!(reviews)
    for (id, path, name) in (
        ("test-tlsf-owner-allocator-abi-parameters",
            "src/core/storage/tlsf_owner_test.odin", "tlsf_owner_test_allocator_proc"),
        ("tlsf-owner-allocator-abi-parameters",
            "src/core/storage/tlsf_owner.odin", "tlsf_owner_allocator_proc"),
        ("test-collection-backing-allocator-abi-parameters",
            "src/collections/storage_failure_test.odin", "collections_test_reject_backing"),
        ("test-replay-backing-allocator-abi-parameters",
            "src/persistence/userdata/library_storage_test.odin", "userdata_replay_reject_backing"))
        push!(reviews, ReviewedComplexity(
            id, path, :odin, name, :parameters,
            "The allocator callback implements Odin's required seven-parameter ABI.";
            response=Ignore))
    end
    return reviews
end

"""Add reviewed metric policies for one animation state-machine module."""
function add_animation_loop_reviews!(reviews, path)
    functions = (
        ("loop", "animation-loop"),
        ("get_view_content", "animation-get-view-content"),
        ("initialize", "animation-initialize"),
        ("reset_cycle_state", "animation-reset-cycle-state"))
    for (function_name, policy_name) in functions
        push!(reviews, ReviewedComplexity(
            "$policy_name-lines:$path", path, :julia, function_name,
            :executable_lines, AnimationLoopReason;
            response=Ignore, minimum_matches=0))
        push!(reviews, ReviewedComplexity(
            "$policy_name-branching:$path", path, :julia, function_name,
            :cyclomatic_complexity, AnimationLoopReason;
            response=Ignore, minimum_matches=0))
    end
end

"""Return reviewed function metric policies for animation state-machine loops."""
function animation_loop_reviews()
    reviews = ReviewedComplexity[]
    foreach(path -> add_animation_loop_reviews!(reviews, path), AnimationLoopFiles)
    add_animation_reviews!(reviews)
    add_allocator_callback_reviews!(reviews)
end

AnalysisSettings(
    BaseSettings.profile,
    BaseSettings.failure_threshold,
    BaseSettings.thresholds,
    [
        ScanProfile(:default, DefaultExcludes),
        ScanProfile(:all, AllExcludes),
        ScanProfile(:aspirational, DefaultExcludes),
    ],
    euclid_rule_settings(),
    euclid_naming_settings(),
    JetSettings([
        JetEntryPoint(
            "latex-canonical-presentation",
            "src/julia/latex.jl",
            EuclidAnalysisRoots.EuclidLatex.prime_latex!,
            (Ptr{Cvoid},)),
    ]),
    OdinBuildSettings([
        OdinBuildTarget(
            "application",
            "src",
            "euclid-analysis",
            [
                "-vet",
                "-strict-style",
                "-disallow-do",
                "-warnings-as-errors",
                "-extra-linker-flags:$(native_linker_flags())",
            ]),
    ]),
    ReturnTupleSettings(2, 2),
    ParameterCountSettings(8, 5, 8),
    FunctionMetricSettings(
        BaseSettings.function_metrics.julia_lines,
        BaseSettings.function_metrics.odin_lines,
        BaseSettings.function_metrics.julia_cyclomatic,
        BaseSettings.function_metrics.odin_cyclomatic,
        animation_loop_reviews();
        odin_line_count_mode=:aggregate_initializers,
        odin_flat_switch_enabled=true,
        odin_flat_switch_max_outside_lines=6),
    euclid_architecture_settings(),
    AllocationSettings(
        BaseSettings.allocations.known_procedures,
        [
            BaseSettings.allocations.source_patterns...;
            AllocatorSourcePattern("builder.allocator", :custom);
            AllocatorSourcePattern("operations.allocator", :custom);
            AllocatorSourcePattern("owner.backing_allocator", :custom);
            AllocatorSourcePattern("store.allocator", :custom);
            AllocatorSourcePattern("store.payload_allocator", :custom);
            AllocatorSourcePattern("state.allocator", :custom);
            AllocatorSourcePattern("state.borrowed_allocator", :custom)
        ],
        [
            AllocationResponseOverride(r"_test\.odin$", :context, Ignore),
        ],
        ReviewedAllocationPolicy[
            ReviewedAllocationPolicy(
                "userdata-recording-save-action-scratch",
                "src/persistence/userdata/recordings.odin",
                "store_user_recording_load_source",
                :temporary,
                "The validated take is bounded by RECORDING_MAX_ACTIONS, consumed synchronously by the save transaction, and released before the worker task returns.";
                operation="make",
                target="[]recording.Recording_Action",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "bridge-active-operation-scene-batch",
                "src/bridge/host/active_operations.odin",
                "commit_active_operation_sample",
                :temporary,
                "The native scene batch is committed synchronously and reclaimed at the temporary allocator reset.";
                operation="new",
                target="bridge_scene.Scene_Command_Batch",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "bridge-animation-recording-region-scene-batch",
                "src/bridge/host/animation_recording_playback.odin",
                "animation_recording_playback_reveal_region",
                :temporary,
                "The region reveal batch is committed synchronously and reclaimed at the temporary allocator reset.";
                operation="new",
                target="bridge_scene.Scene_Command_Batch",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "bridge-animation-recording-label-scene-batch",
                "src/bridge/host/animation_recording_playback.odin",
                "animation_recording_playback_reveal_label",
                :temporary,
                "The label reveal batch is committed synchronously and reclaimed at the temporary allocator reset.";
                operation="new",
                target="bridge_scene.Scene_Command_Batch",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "builder-circle-edit-scene-batch",
                "src/bridge/host/builder_scheduler.odin",
                "builder_commit_circle_edit",
                :temporary,
                "The circle edit batch is committed synchronously and reclaimed at the temporary allocator reset.";
                operation="new",
                target="bridge_scene.Scene_Command_Batch",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "builder-line-edit-scene-batch",
                "src/bridge/host/builder_scheduler.odin",
                "builder_commit_line_edit",
                :temporary,
                "The line edit batch is committed synchronously and reclaimed at the temporary allocator reset.";
                operation="new",
                target="bridge_scene.Scene_Command_Batch",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "builder-point-edit-scene-batch",
                "src/bridge/host/builder_scheduler.odin",
                "builder_commit_edit",
                :temporary,
                "The point edit batch is committed synchronously and reclaimed at the temporary allocator reset.";
                operation="new",
                target="bridge_scene.Scene_Command_Batch",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "builder-reset-tool-scene-batch",
                "src/bridge/host/builder_scheduler.odin",
                "builder_reset_tool",
                :temporary,
                "The tool reset batch is committed synchronously and reclaimed at the temporary allocator reset.";
                operation="new",
                target="bridge_scene.Scene_Command_Batch",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "native-conic-test-scene-batch",
                "src/bridge/host/native_conic_modifier_test.odin",
                "native_conic_test_sample",
                :context,
                "The test-only batch uses the current allocator and is freed before the helper returns.";
                operation="new",
                target="bridge_scene.Scene_Command_Batch",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "asset-archive-read-buffer",
                "src/files/files.odin",
                "decode_and_extract_archive_payload",
                :context,
                "The archive read buffer is local to extraction and released before the function returns.";
                operation="allocator-pass",
                target="os.read_entire_file",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "asset-archive-read-buffer-release",
                "src/files/files.odin",
                "decode_and_extract_archive_payload",
                :context,
                "The archive read buffer is released with the allocator used to read it.";
                operation="allocator-pass",
                target="delete",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "asset-archive-inflate-buffer",
                "src/files/files.odin",
                "decode_and_extract_archive_payload",
                :context,
                "The decompressed archive is consumed synchronously and its dynamic buffer is deleted before return.";
                operation="allocator-pass",
                target="deflate.decompress_gzip_from_bytes",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-reader-test-retained-arena-probe",
                "src/sharing/reader_test.odin",
                "sharing_test_parse_retains_caller_arena",
                :unknown,
                "The test allocates from the retained caller-owned arena and releases its backing after the assertion.";
                operation="make",
                target="[]u8",
                allocator_source="result.document.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-frame-popup-input-storage",
                "src/view/frame.odin",
                "prepare_sdl_frame",
                :temporary,
                "Bounded popup event storage is used for frame input routing and reclaimed at the frame temporary allocator reset.";
                operation="new",
                target="Sdl_Ui_Input_Storage",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-frame-routed-input-storage",
                "src/view/frame.odin",
                "prepare_sdl_frame",
                :temporary,
                "Bounded routed keyboard events are used during frame preparation and reclaimed at the frame temporary allocator reset.";
                operation="make",
                target="[]input.Input_Event",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-frame-draw-encoder",
                "src/view/frame.odin",
                "encode_sdl_geometry_frame",
                :temporary,
                "The draw encoder is used for one geometry frame and reclaimed at the frame temporary allocator reset.";
                operation="new",
                target="native.Draw_Encoder",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-terminal-foreground-exclusions",
                "src/view/terminal/render.odin",
                "terminal_draw_content",
                :temporary,
                "Bounded foreground attachment exclusions are used during Terminal drawing and reclaimed at the frame temporary allocator reset.";
                operation="make",
                target="[]geometry.Rectangle",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # Shared arena ownership reserves virtual storage with explicit lifecycle.
            ReviewedAllocationPolicy(
                "core-arena-owner-growing-reservation",
                "src/core/storage/arena_owner.odin",
                "arena_owner_growing_init",
                :arena,
                "Owner-scoped growing storage is reset in bulk and explicitly destroyed.";
                operation="arena_init_growing",
                target="arena",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "debug-allocation-context-restoration",
                "src/main.odin",
                "run_debug_application",
                :context,
                "The original process allocator seeds the debug tracking domain and is restored after the application returns.";
                operation="allocator-alias",
                target="original_allocator",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "harness-asset-config-owner-allocator",
                "src/harness/main.odin",
                "run_harness",
                :context,
                "The harness root selects one allocator for its asset-root config and passes that same owner to destruction before returning.";
                operation="allocator-pass",
                target="files.make_asset_root_config",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "harness-asset-config-owner-destroy",
                "src/harness/main.odin",
                "run_harness",
                :context,
                "The harness releases the asset-root config with the allocator selected when its owner was created.";
                operation="allocator-pass",
                target="files.destroy_asset_root_config",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "runtime-session-general-state-owner-release",
                "src/view/runtime_session.odin",
                "make_animations_state",
                :context,
                "The runtime-session owner releases its startup state with the same process allocator when resource initialization fails.";
                operation="allocator-pass",
                target="free",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-graphics-service-owner-release",
                "src/view/terminal/service/terminal_graphics_service.odin",
                "terminal_graphics_runtime_destroy",
                :context,
                "The display owner frees the reusable graphics service with the process allocator after service shutdown and before task-pool teardown.";
                operation="allocator-pass",
                target="free",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "desktop-callback-owner-release",
                "src/app/desktop.odin",
                "run_desktop_application",
                :context,
                "The process entry owner frees its callback envelope with the allocating process context only after the SDL callback runner returns and all callbacks have retired.";
                operation="allocator-pass",
                target="free",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "content-builder-process-input",
                "tools/content_builder/main.odin",
                "main",
                :context,
                "The process entry point reads the bounded canonical input into its root allocator and releases the bytes before exit.";
                operation="allocator-pass",
                target="os.read_entire_file",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "runtime-session-julia-service-owner-allocator",
                "src/view/runtime_session.odin",
                "session_start_julia_service",
                :context,
                "The runtime-session boundary selects the process tracking allocator for the Julia service, whose constructor retains it through service teardown.";
                operation="allocator-pass",
                target="julia.create_julia_runtime_service",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "loading-julia-service-owner-allocator",
                "src/view/loading.odin",
                "window_loading_start_julia",
                :context,
                "The startup owner selects the process tracking allocator for the Julia service, whose constructor retains it through service teardown.";
                operation="allocator-pass",
                target="julia.create_julia_runtime_service",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-sdl-draw-runtime-reservation",
                "src/view/native/sdl_draw_runtime.odin",
                "sdl_draw_runtime_allocate_storage",
                :arena,
                "Display-owned fixed renderer staging is released with the SDL draw runtime.";
                operation="arena_init_static",
                target="runtime^.arena",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "view-font-cache-metadata-reservation",
                "src/view/font/font.odin",
                "font_metadata_arena_init",
                :arena,
                "The cache reserves one bounded metadata arena and destroys it only after canonical, optional, and ink allocations are released.";
                operation="arena_init_static",
                target="arena",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "view-font-optional-raster-glyph-metadata",
                "src/view/font/font.odin",
                "font_raster_instance_glyphs_init",
                :custom,
                "Optional raster glyph tables use the cache-owned TLSF domain and retain a separate 64 MiB admission budget. " *
                    "Retirement reuses freed blocks without charging canonical metadata.";
                operation="make",
                target="[]Font_Glyph_Record",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-core-arena-owner-partial-init",
                "src/core/storage/arena_owner_test.odin",
                "arena_owner_test_init_failure",
                :arena,
                "Test reservation is deliberately followed by failure to verify cleanup.";
                operation="arena_init_growing",
                target="arena",
                certainty=:definite,
                response=Ignore),
            custom_test_allocation_reviews()...,
            sqlite_validator_allocation_reviews()...,
            ReviewedAllocationPolicy(
                "test-evidence-allocation-snapshot-pressure",
                "src/evidence/allocation/allocation_test.odin",
                "allocation_test_snapshot_records_pressure",
                :custom,
                "Tracked test bytes remain live only through the pressure snapshot and are explicitly deleted before domain destruction.";
                operation="make",
                target="[]byte",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-framebuffer-operation-pixels",
                "src/view/capture/framebuffer_test.odin",
                "framebuffer_test_allocate",
                :custom,
                "Test capture pixels belong to the fixture allocator and are released by the injected unload operation.";
                operation="make",
                target="[]u8",
                allocator_source="state.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # Display capture pixels share one synchronous transaction arena and are
            # invalidated together by the owner-controlled reset after final release.
            ReviewedAllocationPolicy(
                "view-sdl-framebuffer-capture-pixels",
                "src/view/capture/backend/sdl_framebuffer.odin",
                "sdl_framebuffer_allocate",
                :custom,
                "Capture pixels belong to the display-owned growing arena and are reclaimed by the final transaction reset or owner destruction.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # One fixed RGBA staging buffer is reused for the active GIF stream and
            # explicitly released on close, abort, failed begin, or display unbind.
            ReviewedAllocationPolicy(
                "view-sdl-gif-encoder-staging",
                "src/view/native/sdl_gif_encoder.odin",
                "sdl_gif_encoder_begin",
                :custom,
                "One capture-scoped RGBA staging buffer is reused for every encoded frame and explicitly released on every terminal path.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # Renderer command streams are fixed-capacity allocations from one static
            # display-owned arena destroyed with the native draw runtime.
            ReviewedAllocationPolicy(
                "view-sdl-draw-core-storage",
                "src/view/native/sdl_draw_runtime.odin",
                "sdl_draw_runtime_allocate_core_storage",
                :custom,
                "Four core draw streams and four reusable shadow scratch streams share the native runtime arena and are released when that arena is destroyed.";
                operation="make",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=8,
                maximum_matches=9),
            ReviewedAllocationPolicy(
                "view-sdl-draw-custom-storage",
                "src/view/native/sdl_draw_runtime.odin",
                "sdl_draw_runtime_allocate_custom_storage",
                :custom,
                "Six fixed-capacity stroke and dust streams share the native runtime arena and are released when that arena is destroyed.";
                operation="make",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=6,
                maximum_matches=6),
            ReviewedAllocationPolicy(
                "view-native-dust-atlas-staging",
                "src/view/world/particles_encoder.odin",
                "initialize_native_dust_atlas",
                :temporary,
                "Fixed atlas pixels are consumed by the synchronous texture upload and reclaimed at the temporary-allocator reset.";
                operation="make",
                target="[]u8",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # Shared bounded builders grow within an explicit bulk-lifetime owner.
            ReviewedAllocationPolicy(
                "core-bounded-byte-builder-growth",
                "src/core/storage/bounded_builder.odin",
                "bounded_byte_builder_reserve",
                :custom,
                "Hard-limit-checked geometric byte storage is reclaimed by the allocator owner at reset or destruction.";
                operation="make",
                target="[]u8",
                allocator_source="builder.allocator",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "core-bounded-element-builder-growth",
                "src/core/storage/bounded_builder.odin",
                "bounded_element_builder_reserve",
                :custom,
                "Hard-limit-checked geometric plain-element storage is reclaimed by the allocator owner at reset or destruction.";
                operation="make",
                target="[]Element",
                allocator_source="builder.allocator",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "core-animation-note-buffer",
                "src/core/animation/memory.odin",
                "animation_memory_note_buffer",
                :custom,
                "The bounded note buffer is allocated once per animation generation, reused across placements, and retired by shared animation-memory reset or destruction.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "core-animation-value-store-payload",
                "src/core/animation/value_store.odin",
                "animation_value_store_insert",
                :custom,
                "Quota-checked opaque payload is retired by shared animation-memory reset or destruction.";
                operation="make",
                target="[]u8",
                allocator_source="store.allocator",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "core-animation-value-pending-payload",
                "src/core/animation/value_store.odin",
                "animation_value_pending_allocate_storage",
                :custom,
                "Validated pending payload storage is retired by shared animation-memory reset or destruction.";
                operation="make",
                target="[]u8",
                allocator_source="store.allocator",
                certainty=:definite,
                response=Ignore),
            # Terminal model storage is quota-bounded and reclaimed by its owner.
            ReviewedAllocationPolicy(
                "terminal-animation-pixels",
                "src/terminal/attachment/animation.odin",
                "animation_allocate",
                :custom,
                "Quota-checked animation pixels are released by attachment removal or store destruction.";
                operation="make",
                target="[]u8",
                allocator_source="store.payload_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-animation-frames",
                "src/terminal/attachment/animation.odin",
                "animation_allocate",
                :custom,
                "Quota-checked frame descriptors are released with their animation payload.";
                operation="make",
                target="[]Animation_Frame",
                allocator_source="store.payload_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-kitty-animation-pixels",
                "src/terminal/attachment/kitty_animation.odin",
                "kitty_animation_allocate",
                :custom,
                "Quota-checked replacement pixels are released on commit rollback or attachment teardown.";
                operation="make",
                target="[]u8",
                allocator_source="store.payload_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-kitty-animation-frames",
                "src/terminal/attachment/kitty_animation.odin",
                "kitty_animation_allocate",
                :custom,
                "Quota-checked replacement descriptors are released with their animation pixels.";
                operation="make",
                target="[]Animation_Frame",
                allocator_source="store.payload_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-attachment-admit-payload",
                "src/terminal/attachment/store.odin",
                "attachment_admit",
                :custom,
                "Exact admitted payload storage is released by removal, eviction, or store destruction.";
                operation="make",
                target="[]u8",
                allocator_source="store.payload_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-attachment-reserve-payload",
                "src/terminal/attachment/store.odin",
                "attachment_reserve",
                :custom,
                "Exact pending payload storage is released by publication, cancellation, or store destruction.";
                operation="make",
                target="[]u8",
                allocator_source="store.payload_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-transfer-payload",
                "src/terminal/attachment/store.odin",
                "transfer_begin",
                :custom,
                "Limit-checked transfer storage is released on completion or store destruction.";
                operation="make",
                target="[]u8",
                allocator_source="store.payload_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-attachment-store-table-attachments",
                "src/terminal/attachment/store.odin",
                "store_allocate_tables",
                :custom,
                "Capacity-bounded attachment table is allocated transactionally and released by store destruction or initialization rollback.";
                operation="make",
                target="[]Attachment_Entry",
                allocator_source="table_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-attachment-store-table-placements",
                "src/terminal/attachment/store.odin",
                "store_allocate_tables",
                :custom,
                "Capacity-bounded placement table is allocated transactionally and released by store destruction or initialization rollback.";
                operation="make",
                target="[]Placement_Entry",
                allocator_source="table_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-attachment-store-table-transfers",
                "src/terminal/attachment/store.odin",
                "store_allocate_tables",
                :custom,
                "Capacity-bounded transfer table is allocated transactionally and released by store destruction or initialization rollback.";
                operation="make",
                target="[]Transfer_Entry",
                allocator_source="table_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-attachment-store-table-residency",
                "src/terminal/attachment/store.odin",
                "store_allocate_tables",
                :custom,
                "Capacity-bounded residency table is allocated transactionally and released by store destruction or initialization rollback.";
                operation="make",
                target="[]Residency_Entry",
                allocator_source="table_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-placement-checkpoint-placements",
                "src/terminal/attachment/store.odin",
                "placement_checkpoint_init",
                :custom,
                "Placement-capacity mirror is allocated transactionally, reused across captures, and released by checkpoint destruction.";
                operation="make",
                target="[]Placement_Entry",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-placement-checkpoint-pins",
                "src/terminal/attachment/store.odin",
                "placement_checkpoint_init",
                :custom,
                "Placement-capacity attachment identity mirror is rolled back on partial failure and released by checkpoint destruction.";
                operation="make",
                target="[]Attachment_Id",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-clipboard-action-queue",
                "src/terminal/clipboard/clipboard.odin",
                "clipboard_action_queue_init",
                :custom,
                "Fixed-capacity action queue storage is retained by the Terminal clipboard owner and released by queue destruction.";
                operation="make",
                target="[]Clipboard_Action",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-grid-cells",
                "src/terminal/grid/grid.odin",
                "grid_init",
                :custom,
                "Geometry-bounded contiguous cell storage is rolled back on partial initialization and released by grid destruction.";
                operation="make",
                target="[]Cell",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-grid-rows",
                "src/terminal/grid/grid.odin",
                "grid_init",
                :custom,
                "Geometry-bounded row descriptors are rolled back on partial initialization and released by grid destruction.";
                operation="make",
                target="[]Row",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-grid-editing-state",
                "src/terminal/grid/grid.odin",
                "grid_init",
                :custom,
                "One stable editing-state slot is allocated with each grid and released by grid destruction.";
                operation="make",
                target="[]Grid_Editing_State",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-grid-snapshot-cells",
                "src/terminal/grid/grid.odin",
                "snapshot_init",
                :custom,
                "Exact visible-cell snapshot is rolled back on partial initialization and released by snapshot destruction.";
                operation="make",
                target="[]Cell",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-grid-snapshot-rows",
                "src/terminal/grid/grid.odin",
                "snapshot_init",
                :custom,
                "Exact visible-row metadata snapshot is released with its owning snapshot.";
                operation="make",
                target="[]Snapshot_Row",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-reflow-cells",
                "src/terminal/grid/reflow.odin",
                "reflow_allocate",
                :custom,
                "Shape-bounded reflow cells are allocated failure-atomically and released by reflow destruction.";
                operation="make",
                target="[]Cell",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-reflow-rows",
                "src/terminal/grid/reflow.odin",
                "reflow_allocate",
                :custom,
                "Shape-bounded reflow row descriptors are allocated failure-atomically and released by reflow destruction.";
                operation="make",
                target="[]Reflow_Row",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-reflow-old-boundaries",
                "src/terminal/grid/reflow.odin",
                "reflow_allocate",
                :custom,
                "Shape-bounded old-to-semantic boundary map is allocated failure-atomically and released by reflow destruction.";
                operation="make",
                target="[]Reflow_Old_To_Semantic",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-reflow-new-boundaries",
                "src/terminal/grid/reflow.odin",
                "reflow_allocate",
                :custom,
                "Shape-bounded semantic-to-new boundary map is allocated failure-atomically and released by reflow destruction.";
                operation="make",
                target="[]Reflow_Semantic_To_New",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-primary-reflow-source-rows",
                "src/terminal/grid/reflow.odin",
                "primary_reflow_source",
                :custom,
                "Source descriptors are bounded by retained rows and freed after primary reflow preparation or on failure.";
                operation="make",
                target="[]Reflow_Source_Row",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-checkpoint-reflow-source-rows",
                "src/terminal/grid/reflow.odin",
                "reflow_checkpoint_source",
                :custom,
                "Source descriptors are bounded by checkpoint rows and freed after checkpoint reflow preparation or on failure.";
                operation="make",
                target="[]Reflow_Source_Row",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-scrollback-cells",
                "src/terminal/grid/scrollback.odin",
                "scrollback_init",
                :custom,
                "Capacity-and-geometry-bounded cell ring is rolled back on partial initialization and released by scrollback destruction.";
                operation="make",
                target="[]Cell",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-scrollback-rows",
                "src/terminal/grid/scrollback.odin",
                "scrollback_init",
                :custom,
                "Fixed-capacity row metadata ring is released with its owning scrollback.";
                operation="make",
                target="[]Scrollback_Row",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-display-checkpoint-cells",
                "src/terminal/grid/scrollback.odin",
                "display_checkpoint_init",
                :custom,
                "Exact grid and scrollback cell mirrors are allocated transactionally, reused across captures, and released by checkpoint destruction.";
                operation="make",
                target="[]Cell",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=2,
                maximum_matches=2),
            ReviewedAllocationPolicy(
                "terminal-display-checkpoint-grid-rows",
                "src/terminal/grid/scrollback.odin",
                "display_checkpoint_init",
                :custom,
                "Exact visible-row metadata mirror is released by checkpoint destruction or initialization rollback.";
                operation="make",
                target="[]Snapshot_Row",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-display-checkpoint-scrollback-rows",
                "src/terminal/grid/scrollback.odin",
                "display_checkpoint_init",
                :custom,
                "Exact scrollback row-ring mirror is released by checkpoint destruction or initialization rollback.";
                operation="make",
                target="[]Scrollback_Row",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-display-checkpoint-command-blocks",
                "src/terminal/grid/scrollback.odin",
                "display_checkpoint_init",
                :custom,
                "Optional command-block mirror is bounded by shell history and released by checkpoint destruction or initialization rollback.";
                operation="make",
                target="[]termmodel.Command_Block",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-history-text-storage",
                "src/terminal/history/termhist.odin",
                "termhist_allocate_storage",
                :custom,
                "Editor text and backup release through the borrowed domain; its owner controls reclamation.";
                operation="make",
                target="[]u8",
                allocator_source="state.borrowed_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=2,
                maximum_matches=2),
            ReviewedAllocationPolicy(
                "terminal-history-newline-normalization",
                "src/terminal/history/termhist.odin",
                "termhist_replace_normalized_range",
                :custom,
                "Temporary normalized input is allocated from the history owner's borrowed allocator, released before return, and allocation failure rejects the edit before draft mutation.";
                operation="make",
                target="[]u8",
                allocator_source="state.borrowed_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-hyperlink-registry",
                "src/terminal/hyperlink/hyperlink.odin",
                "hyperlink_registry_init",
                :custom,
                "Fixed-capacity hyperlink entries are retained by the registry and released by registry destruction.";
                operation="make",
                target="[]Hyperlink_Entry",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-unix-backend-workspace-storage",
                "src/terminal/session/unix_backend_unix.odin",
                "unix_terminal_backend_init",
                :custom,
                "Fixed native launch workspace is allocated from the backend arena and reclaimed when that arena is destroyed on failure or teardown.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-windows-backend-workspace-storage",
                "src/terminal/session/windows_backend_windows.odin",
                "windows_terminal_backend_init",
                :custom,
                "Fixed native launch workspace is allocated from the backend arena and reclaimed when that arena is destroyed on failure or teardown.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-shell-integration-command-blocks",
                "src/terminal/shell_integration/shell_integration.odin",
                "shell_integration_init",
                :custom,
                "Fixed-capacity command-block ring is retained by shell integration and released by explicit destruction.";
                operation="make",
                target="[]termmodel.Command_Block",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-terminal-highlight-storage",
                "src/view/terminal/highlighting.odin",
                "terminal_highlight_init",
                :custom,
                "One fixed-capacity source/run cache and provenance workspace is allocated per Terminal generation from its owner allocator, freed at Terminal teardown before generation reset, and never grows during edits or frames.";
                operation="new",
                target="model.Terminal_Highlighting",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-history-undo-snapshot-growth",
                "src/terminal/history/undo.odin",
                "termhist_reserve_undo",
                :custom,
                "Undo descriptors grow geometrically through the history owner's borrowed allocator and reuse retained capacity across prompt and branch resets; superseded arena backing is reclaimed at animation-generation reset.";
                operation="make",
                target="[]Termhist_Snapshot",
                allocator_source="state.borrowed_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "terminal-history-buffer-growth",
                "src/terminal/history/termhist.odin",
                "termhist_ensure_u8_capacity",
                :custom,
                "UTF-8 buffer growth replaces storage and issues releases through the borrowed allocation domain.";
                operation="make",
                target="[]u8",
                allocator_source="state.borrowed_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-animation-memory-generation-payload",
                "src/core/animation/memory_test.odin",
                "animation_model_test_animation_memory_advances_generation",
                :custom,
                "Test payload is invalidated by generation reset and its arena is destroyed by deferred fixture teardown.";
                operation="make",
                target="[]u8",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-animation-memory-destroy-payload",
                "src/core/animation/memory_test.odin",
                "animation_model_test_animation_memory_destroy_preserves_diagnostics",
                :custom,
                "Test payload is released by the explicit destroy whose terminal diagnostics the test verifies.";
                operation="make",
                target="[]u8",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "dynview-math-kern-record-cache",
                "src/dynview/math/shaping_cache.odin",
                "cache_math_kern_records",
                :custom,
                "Exact-size immutable kern-table storage is reclaimed when the cache arena is reset or destroyed.";
                operation="make",
                target="[]fontmodel.Font_Math_Kern_Table",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "dynview-math-accent-source-cache",
                "src/dynview/math/shaping_cache.odin",
                "cache_math_accent_source_records",
                :custom,
                "Exact-size immutable accent-source storage is reclaimed when the cache arena is reset or destroyed.";
                operation="make",
                target="[][2]fontmodel.Font_Math_Stretch_Source",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "bridge-interface-registry-growing-arena",
                "src/bridge/animation/registry.odin",
                "ensure_julia_interface_instance_registry_arena",
                :arena,
                "One interface-generation arena is bulk-reset on reuse or rollback and destroyed at service teardown.";
                operation="arena_init_growing",
                target="iface^.animation_registry_arena",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "bridge-catalog-snapshot-registry-nodes",
                "src/bridge/animation/catalog.odin",
                "content_generation_allocate_nodes",
                :unknown,
                "Generation-local registry nodes and copied catalogue strings use the interface arena, which is bulk-reset on rollback and destroyed at interface teardown.";
                operation="new",
                target="bridgemodel.Euclid_Julia_Animation_Interface",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "content-service-generation-snapshots",
                "src/view/content/service.odin",
                "content_service_init_generations",
                :custom,
                "The active and staged complete content generation slots are allocated once from the service-owned mutex-wrapped TLSF allocator; their stable arena owners are destroyed after the worker joins.";
                operation="new",
                target="Content_Generation",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=2,
                maximum_matches=2),
            ReviewedAllocationPolicy(
                "sqlite-immutable-open-uri-scratch",
                "src/sqlite/connection.odin",
                "sqlite_open_filename",
                :custom,
                "The escaped immutable URI is built in the caller-provided scratch allocator and consumed synchronously by sqlite3_open_v2; the caller reclaims the temporary bytes with that allocator's reset.",
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # Explorer allocator provenance (all calls forward the same allocator):
            # src/view/terminal/service/terminal_service.odin: terminal_service_enter
            # -> src/view/terminal/lifecycle.odin: terminal_init_for_animation
            #    obtains animation_memory_allocator(&state.animation_memory)
            # -> terminal_init_with_allocator -> terminal_construct_candidate
            # -> src/view/terminal/history_explorer.odin: history_explorer_init
            # -> history_explorer_allocate_buffers.
            ReviewedAllocationPolicy(
                "view-terminal-history-explorer-rows",
                "src/view/terminal/history_explorer.odin",
                "history_explorer_allocate_buffers",
                :custom,
                "One fixed-capacity candidate row buffer uses the animation-generation allocator forwarded through the Terminal initialization graph above. Allocation failure rolls back unpublished buffers; history_explorer_destroy releases published storage during Terminal teardown before animation-memory retirement.";
                operation="make",
                target="[]termhiststore.History_Candidate_Summary",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-terminal-history-explorer-text",
                "src/view/terminal/history_explorer.odin",
                "history_explorer_allocate_buffers",
                :custom,
                "Two fixed-capacity buffers for candidate summaries and exact-source preview use the animation-generation allocator forwarded through the Terminal initialization graph above. Allocation failure rolls back unpublished buffers; history_explorer_destroy releases published storage during Terminal teardown before animation-memory retirement.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=2,
                maximum_matches=2),
            ReviewedAllocationPolicy(
                "view-terminal-retained-text",
                "src/view/terminal/lifecycle.odin",
                "terminal_init_retained_text",
                :custom,
                "Three fixed-capacity editable-text buffers are allocated transactionally from the Terminal owner allocator and reclaimed with that allocator after semantic teardown.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=3,
                maximum_matches=3),
            ReviewedAllocationPolicy(
                "view-terminal-retained-title-state",
                "src/view/terminal/lifecycle.odin",
                "terminal_init_retained_storage",
                :custom,
                "One stable title-state slot is published only after complete Terminal initialization and reclaimed with the Terminal owner allocator.";
                operation="make",
                target="[]termemulator.Terminal_Title_State",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-terminal-retained-display-checkpoint",
                "src/view/terminal/lifecycle.odin",
                "terminal_init_retained_storage",
                :custom,
                "One stable display-checkpoint owner slot is published after initialization and reclaimed with the Terminal owner allocator after checkpoint teardown.";
                operation="make",
                target="[]termgrid.Display_Checkpoint",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-terminal-retained-synchronized-output",
                "src/view/terminal/lifecycle.odin",
                "terminal_init_retained_storage",
                :custom,
                "One stable synchronized-output slot is published after initialization and reclaimed with the Terminal owner allocator after semantic teardown.";
                operation="make",
                target="[]termemulator.Synchronized_Output_State",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-terminal-retained-attachment-store",
                "src/view/terminal/lifecycle.odin",
                "terminal_init_retained_storage",
                :custom,
                "One stable attachment-store slot is published after initialization and reclaimed with the Terminal owner allocator after store teardown.";
                operation="make",
                target="[]termattachment.Store",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-terminal-retained-graphics-parser",
                "src/view/terminal/lifecycle.odin",
                "terminal_init_retained_storage",
                :custom,
                "One stable graphics-parser slot is published after initialization and reclaimed with the Terminal owner allocator after parser teardown.";
                operation="make",
                target="[]gfxprotocol.Graphics_Parser_State",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-terminal-retained-hyperlink-registry",
                "src/view/terminal/lifecycle.odin",
                "terminal_init_retained_storage",
                :custom,
                "One stable hyperlink-registry slot is published after initialization and reclaimed with the Terminal owner allocator after registry teardown.";
                operation="make",
                target="[]termhyperlink.Hyperlink_Registry",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-terminal-retained-clipboard-queue",
                "src/view/terminal/lifecycle.odin",
                "terminal_init_retained_storage",
                :custom,
                "One stable clipboard-queue slot is published after initialization and reclaimed with the Terminal owner allocator after queue teardown.";
                operation="make",
                target="[]termclipboard.Clipboard_Action_Queue",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-terminal-retained-shell-integration",
                "src/view/terminal/lifecycle.odin",
                "terminal_init_retained_storage",
                :custom,
                "One stable shell-integration slot is published after initialization and reclaimed with the Terminal owner allocator after shell-state teardown.";
                operation="make",
                target="[]termshellintegration.Shell_Integration_State",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-terminal-selection-line-table",
                "src/view/terminal/clipboard.odin",
                "terminal_view_selection_text",
                :temporary,
                "Frame-local line views are bounded by the selected terminal extent, do not escape clipboard composition, and are reclaimed at temporary-allocator reset.";
                operation="make",
                target="[]string",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-terminal-alternate-screen-cell-snapshot",
                "src/terminal/emulator/interpreter_test.odin",
                "termgrid_test_interpreter_alternate_screen_restores_primary",
                :temporary,
                "Test-only exact cell snapshot remains local to one assertion sequence and is reclaimed at temporary-allocator reset.";
                operation="make",
                target="[]Cell",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # Bridge Animations Allocations ; these use a dedicated arena
            ReviewedAllocationPolicy(
                "bridge-animation-lookup-arena",
                "src/bridge/animation/catalog.odin",
                "animation_lookup_allocate",
                :unknown,
                "A dedicated arena is used to allocate lookup information.";
                operation="make",
                target="[]bridgemodel.Euclid_Julia_Animation_Lookup_Entry",
                certainty=:definite,
                response=Ignore),
            # Communication links own one bounded TLSF pool and reclaim transferred data.
            ReviewedAllocationPolicy(
                "bridge-runtime-service-bootstrap",
                "src/bridge/host/runtime_service.odin",
                "create_julia_runtime_service_with_worker",
                :custom,
                "The service object is allocated with the caller-supplied bootstrap allocator, retained by the service, and freed only after worker shutdown and service-owned storage teardown.";
                operation="new",
                target="Julia_Runtime_Service",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # Display presentation allocations live for one runtime session.
            ReviewedAllocationPolicy(
                "view-presentation-runtime-storage",
                "src/view/presentation/presentation_runtime.odin",
                "create_presentation_runtime",
                :context,
                "Display-owned presentation state is created once per process run and explicitly destroyed after parse work joins.";
                operation="new",
                target="Presentation_Runtime",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-presentation-parse-result-storage",
                "src/view/presentation/presentation_runtime.odin",
                "create_presentation_runtime",
                :context,
                "Display-owned parser result storage persists for one process run and is explicitly destroyed with its presentation runtime.";
                operation="new",
                target="dyncore.Dynview_Parse_Result",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-presentation-staging-storage",
                "src/view/presentation/presentation_runtime.odin",
                "create_presentation_runtime",
                :context,
                "Display-owned Dynview staging persists for one process run and is explicitly destroyed with its presentation runtime.";
                operation="new",
                target="dynviewmodel.Dynview_System",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # Native document storage and layout scratch use explicit allocator owners.
            ReviewedAllocationPolicy(
                "dynview-document-store-parse-result",
                "src/dynview/core/document_store.odin",
                "document_store_intern_keyed",
                :temporary,
                "One parse result is explicitly freed from the temporary allocator before interning returns.";
                operation="new",
                target="Dynview_Parse_Result",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "dynview-document-store-blob",
                "src/dynview/core/document_store.odin",
                "document_store_allocate_blob",
                :custom,
                "Quota-checked immutable document bytes are owned by the store arena and retired on reset or destruction.";
                operation="make",
                target="[]u64",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "dynview-document-break-candidates",
                "src/dynview/layout/optimal.odin",
                "document_break_allocate_scratch",
                :custom,
                "Bounded candidate scratch belongs to the caller's layout transaction arena.";
                operation="make",
                target="[]Document_Break_Candidate",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "dynview-document-break-states",
                "src/dynview/layout/optimal.odin",
                "document_break_allocate_scratch",
                :custom,
                "Bounded state scratch belongs to the caller's layout transaction arena.";
                operation="make",
                target="[]Document_Break_State",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # Focused Dynview fixtures are reclaimed by their explicit arena owners.
            ReviewedAllocationPolicy(
                "test-prose-shaping-complete-cache",
                "src/dynview/compile/prose_shaping_test.odin",
                "document_prose_shaping_seals_complete_records",
                :custom,
                "Compile-cache fixture storage is reclaimed by deferred arena-owner destruction.";
                operation="new",
                target="dynviewmodel.Dynview_Compile_Cache",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-prose-shaping-stale-cache",
                "src/dynview/compile/prose_shaping_test.odin",
                "document_prose_shaping_rejects_stale_generation",
                :custom,
                "Compile-cache fixture storage is reclaimed by deferred arena-owner destruction.";
                operation="new",
                target="dynviewmodel.Dynview_Compile_Cache",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-prose-shaping-runtime",
                "src/dynview/compile/prose_shaping_test.odin",
                "document_prose_shaping_measures_semantic_inlines_deterministically",
                :custom,
                "Runtime fixture storage is reclaimed by deferred runtime-arena destruction.";
                operation="new",
                target="dynviewmodel.Dynview_System",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-document-parse-isolated-results",
                "src/dynview/core/document_store_test.odin",
                "document_parse_builds_are_isolated_from_store_state",
                :temporary,
                "Both independent parse results are explicitly freed from the temporary allocator.";
                operation="new",
                target="Dynview_Parse_Result",
                certainty=:definite,
                response=Ignore,
                minimum_matches=2,
                maximum_matches=2),
            ReviewedAllocationPolicy(
                "test-document-parse-legacy-result",
                "src/dynview/core/document_store_test.odin",
                "document_parse_commit_matches_legacy_intern",
                :temporary,
                "The split-path parse result is explicitly freed after comparison with direct interning.";
                operation="new",
                target="Dynview_Parse_Result",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-document-parse-negative-result",
                "src/dynview/core/document_store_test.odin",
                "document_parse_commit_preserves_negative_cache",
                :temporary,
                "The rejected parse result is explicitly freed after negative-cache verification.";
                operation="new",
                target="Dynview_Parse_Result",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-document-parse-retired-result",
                "src/dynview/core/document_store_test.odin",
                "document_parse_commit_rejects_retired_generation",
                :temporary,
                "The stale-generation parse result is explicitly freed after rejection verification.";
                operation="new",
                target="Dynview_Parse_Result",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-document-parse-atomic-result",
                "src/dynview/core/document_store_test.odin",
                "document_parse_split_path_fails_atomically",
                :temporary,
                "The reused failure-path parse result is explicitly freed after transactional checks.";
                operation="new",
                target="Dynview_Parse_Result",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-document-parse-dispatch-result",
                "src/dynview/core/document_store_test.odin",
                "document_parse_commit_preserves_dispatch_rejection",
                :temporary,
                "The unsupported-mode parse result is explicitly freed after rejection verification.";
                operation="new",
                target="Dynview_Parse_Result",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-document-layout-runtime",
                "src/dynview/layout/document_build_test.odin",
                "document_layout_test_runtime",
                :custom,
                "Runtime fixture storage belongs to the caller-provided arena owner.";
                operation="new",
                target="dynviewmodel.Dynview_System",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-dynview-prose-font-runtime",
                "src/view/dynview_test.odin",
                "dynview_track_prose_fonts_includes_effective_variant",
                :custom,
                "Runtime fixture storage is reclaimed by deferred arena-owner destruction.";
                operation="new",
                target="dynviewmodel.Dynview_System",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # Primary Runtime Allocations -- These are all single allocations made once
            ReviewedAllocationPolicy(
                "view-runtime-session-general-state",
                "src/view/runtime_session.odin",
                "make_animations_state",
                :context,
                "Created once at startup with a definitive destruction at application end.";
                operation="new",
                target="core.Euclid_General_State",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "desktop-callback-owner",
                "src/app/desktop.odin",
                "run_desktop_application",
                :context,
                "The process entry owner allocates one stable callback envelope containing the inline window session; its borrowers retire before the SDL callback runner returns and the envelope is freed.";
                operation="new",
                target="Desktop_Application",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-simulation-executor",
                "src/view/simulation/simulation_executor.odin",
                "create_simulation_executor",
                :context,
                "Created once at startup with a definitive destruction at application end.";
                operation="new",
                target="core.Simulation_Executor",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "view-prose-shaping-workspace",
                "src/view/simulation/simulation_executor.odin",
                "create_simulation_executor",
                :context,
                "Bounded workspace created with the executor and released after its worker pool joins.";
                operation="new",
                target="core.Document_Prose_Shaping_Workspace",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "view-font-preparation-arena",
                "src/view/font/async.odin",
                "cache_preparation_arena_init",
                :arena,
                "Reserved once on first optional-font demand, reused across preparations, and destroyed with the font cache.";
                operation="arena_init_static",
                target="cache.preparation_arena",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "view-font-generation-glyph-metadata",
                "src/view/font/font.odin",
                "font_generation_glyphs_init",
                :custom,
                "Exact-size glyph state uses the font cache's bounded TLSF metadata " *
                    "allocator and is released before that cache-owned domain is destroyed.";
                operation="make",
                target="[]Font_Glyph_Record",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "view-font-visible-ink-samples",
                "src/view/font/font.odin",
                "cache_ink_capture_init",
                :custom,
                "Fixed double-buffered visible-ink sample storage sized by " *
                    "FONT_VISIBLE_INK_SAMPLE_CAPACITY, allocated once at font cache " *
                    "initialization and released by cache_ink_capture_destroy during " *
                    "cache teardown. Frame capture and publication never grow it.";
                operation="make",
                target="[]Font_Ink_Sample",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "view-font-harfbuzz-ownership-test-arena",
                "src/view/font/font_test.odin",
                "view_test_harfbuzz_owns_source_and_bounds_output",
                :arena,
                "Test-only arena is destroyed before shaping to verify HarfBuzz copied the source bytes.";
                operation="arena_init_static",
                target="arena",
                certainty=:definite,
                response=Ignore),
            # Font preparation buffers use the dedicated preparation allocator and are
            # released together when preparation is reset or destroyed.
            ReviewedAllocationPolicy(
                "view-font-prepare-glyph-metadata",
                "src/view/font/prepare.odin",
                "prepare_allocate_metadata",
                :custom,
                "Bounded glyph metadata owned by Prepared_Font and released by prepare_destroy or the preparation arena reset.";
                operation="make",
                target="[]Prepared_Glyph",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "view-font-prepare-rectangle-metadata",
                "src/view/font/prepare.odin",
                "prepare_allocate_metadata",
                :custom,
                "Bounded rectangle metadata owned by Prepared_Font and released by prepare_destroy or the preparation arena reset.";
                operation="make",
                target="[]Prepared_Rectangle",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "view-font-prepare-atlas-pixels",
                "src/view/font/prepare.odin",
                "prepare_allocate_atlas",
                :custom,
                "Sized font-atlas storage owned by Prepared_Font and released by prepare_destroy or the preparation arena reset.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore),
            # Task-pool slots are capacity-bounded and released during pool teardown.
            ReviewedAllocationPolicy(
                "taskpool-owned-slots",
                "src/taskpool/taskpool.odin",
                "task_pool_init_backend",
                :custom,
                "Fixed-capacity task slots allocated once during pool initialization and released during pool teardown.";
                operation="make",
                target="[]Task_Slot",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "userdata-test-overlong-path-buffer",
                "src/persistence/userdata/database_test.odin",
                "userdata_paths_are_durable_bounded_and_absolute",
                :temporary,
                "Test-only buffer of DATABASE_PATH_MAX_BYTES + 1 bytes exercises rejection before filesystem access; borrowed synchronously by path validation and reclaimed by the test temporary-allocator reset.";
                operation="make",
                target="[]u8",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "userdata-test-prefixed-path-overflow-buffer",
                "src/persistence/userdata/database_test.odin",
                "userdata_rejected_paths_leave_no_allocations",
                :temporary,
                "Test-only DATABASE_PATH_MAX_BYTES buffer forces overflow after the working-directory prefix is joined; stays outside the allocator under test, is consumed synchronously, and is reclaimed by the test temporary-allocator reset.";
                operation="make",
                target="[]u8",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "taskpool-fence-handles",
                "src/taskpool/taskpool.odin",
                "task_fence_begin",
                :custom,
                "One handle per fixed task slot, released when the deterministic fence is completed.";
                operation="make",
                target="[]Task_Handle",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "taskpool-owned-dispatch-queues",
                "src/taskpool/taskpool.odin",
                "task_pool_init_backend",
                :custom,
                "Exactly three task-capacity index rings reserve helpable, worker-only, and completion queues once before workers start; use the pool-owned mutex-wrapped TLSF budget, never grow during dispatch, and are deleted on partial setup failure or after workers join during destruction.";
                operation="make",
                target="[]int",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=3,
                maximum_matches=3),
            ReviewedAllocationPolicy(
                "taskpool-owned-worker-table",
                "src/taskpool/taskpool.odin",
                "task_pool_init_backend",
                :custom,
                "Fixed worker-count pointer table allocated once from the pool-owned mutex-wrapped TLSF budget before thread startup; partial setup rolls it back, and destruction frees it only after all started workers join.";
                operation="make",
                target="[]^thread.Thread",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "taskpool-owned-worker-contexts",
                "src/taskpool/taskpool.odin",
                "task_pool_init_backend",
                :custom,
                "One stable entry context per configured worker is reserved once in the pool-owned mutex-wrapped TLSF budget; addresses remain valid throughout worker execution, partial setup rolls back the buffer, and destruction releases it after workers join.";
                operation="make",
                target="[]Task_Worker_Data",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "taskpool-test-worker-scratch-buffers",
                "src/taskpool/taskpool_test.odin",
                "task_test_allocate_scratch",
                :temporary,
                "Test-only worker buffers exercise temporary-arena growth and are reclaimed when the worker task scratch is rewound after each joined task.";
                operation="make",
                target="[]u8",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=2,
                maximum_matches=2),
            ReviewedAllocationPolicy(
                "taskpool-test-caller-scratch-buffer",
                "src/taskpool/taskpool_test.odin",
                "task_pool_test_helping_preserves_scratch",
                :temporary,
                "Test-only caller buffer remains live across owner-helped tasks to verify scratch preservation, then is reclaimed by the test temporary-allocator reset.";
                operation="make",
                target="[]u8",
                allocator_source="context.temp_allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            # Native terminal backends reserve one fixed workspace for their complete
            # lifetime and destroy it on initialization failure or backend teardown.
            ReviewedAllocationPolicy(
                "terminal-unix-backend-workspace-arena",
                "src/terminal/session/unix_backend_unix.odin",
                "unix_terminal_backend_init",
                :arena,
                "One fixed-capacity native launch workspace reserved per backend and destroyed on initialization failure or backend teardown.";
                operation="arena_init_static",
                target="backend.workspace_arena",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "terminal-windows-backend-workspace-arena",
                "src/terminal/session/windows_backend_windows.odin",
                "windows_terminal_backend_init",
                :arena,
                "One fixed-capacity native launch workspace reserved per backend and destroyed on initialization failure or backend teardown.";
                operation="arena_init_static",
                target="backend.workspace_arena",
                certainty=:definite,
                response=Ignore),
            # The display state owns one reusable graphics service across Terminal
            # generations and deletes it after shutdown, before task-pool teardown.
            ReviewedAllocationPolicy(
                "view-terminal-graphics-service",
                "src/view/terminal/service/terminal_graphics_service.odin",
                "terminal_graphics_runtime_init",
                :context,
                "Single display-owned service allocated at runtime initialization, reused across Terminal generations, and freed after service shutdown before its task-pool owner.";
                operation="new",
                target="viewgraphics.Service",
                allocator_source="context.allocator",
                certainty=:definite,
                response=Ignore),
            ReviewedAllocationPolicy(
                "evidence-artifact-trace-serialization-buffer",
                "src/evidence/artifact/artifact.odin",
                "artifact_trace_bytes",
                :temporary,
                "Bounded canonical trace bytes are serialized only for the file write and released with context.temp_allocator before the writer returns.";
                operation="make",
                target="[]byte",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "collections-placement-custom-name",
                "src/collections/model.odin",
                "placement_custom_name_replace",
                :custom,
                "The initialized Set's TLSF owner holds optional custom text until replacement, clear, record removal, or Set destruction.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "collections-placement-canonical-name",
                "src/collections/model.odin",
                "placement_canonical_name_set",
                :custom,
                "The initialized display Set's TLSF owner holds copied catalogue labels across Julia generations and releases them on refresh or Set destruction.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "collections-record-copy-text",
                "src/collections/model.odin",
                "append_collection",
                :custom,
                "Optional collection labels are deep-copied into the initialized Set owner and released on clear or destruction.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "collections-owned-label-copy",
                "src/collections/model.odin",
                "copy_owned_label",
                :custom,
                "One optional custom, canonical, or collection label is copied into the initialized Set owner and released by its replacement, removal, or destruction lifecycle.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "collections-record-storage",
                "src/collections/model.odin",
                "collections_allocate_array",
                :custom,
                "The Set's TLSF owner retains actual-sized collection records until growth or owner destruction.";
                operation="make",
                target="[]Collection",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "collections-entry-storage",
                "src/collections/model.odin",
                "entries_allocate_array",
                :custom,
                "The Set's TLSF owner retains actual-sized placement records until growth or owner destruction.";
                operation="make",
                target="[]Entry",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "collections-uuid-index-storage",
                "src/collections/model.odin",
                "index_allocate_array",
                :custom,
                "UUID lookup slots are actual-sized TLSF-owned storage replaced transactionally on index growth and released with the Set.";
                operation="make",
                target="[]Index_Slot",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-semantic-snapshot-nodes",
                "src/view/ui/model/semantic_storage.odin",
                "ui_semantic_snapshot_reserve_nodes",
                :custom,
                "Each stable display snapshot owns reusable node backing in its own TLSF domain; failed admission frees candidates, replacement frees old backing, and focus teardown destroys both domains.";
                operation="make",
                target="[]Ui_Semantic_Node",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-semantic-snapshot-indexes",
                "src/view/ui/model/semantic_storage.odin",
                "ui_semantic_snapshot_reserve_nodes",
                :custom,
                "Identity and traversal indexes grow transactionally with the snapshot node table in its TLSF domain; both candidate failure and replacement release backing before final owner teardown.";
                operation="make",
                target="[]int",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=2,
                maximum_matches=2),
            ReviewedAllocationPolicy(
                "ui-semantic-snapshot-text",
                "src/view/ui/model/semantic_storage.odin",
                "ui_semantic_snapshot_reserve_text",
                :custom,
                "Reusable UTF-8 backing belongs to one display snapshot TLSF domain; growth copies accepted bytes before releasing old backing and focus teardown releases retained storage.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "native-registry-root-insertion",
                "src/accessibility/native_storage.odin",
                "native_id_registry_init", :dynamic_growth,
                "Root insertion uses the TLSF-owned record capacity reserved during registry initialization; registry teardown releases the backing after callback drain.";
                operation="append", response=Ignore,
                minimum_matches=1, maximum_matches=1),
            ReviewedAllocationPolicy(
                "native-registry-index-growth",
                "src/accessibility/native_storage.odin",
                "native_id_resolve", :dynamic_growth,
                "Both indexes retain their native TLSF allocator from initialization. Growth is admitted before mapping insertion, failure preserves accepted mappings, and registry teardown destroys both tables.";
                operation="reserve", response=Ignore,
                minimum_matches=2, maximum_matches=2),
            ReviewedAllocationPolicy(
                "native-registry-slot-growth",
                "src/accessibility/native_storage.odin",
                "native_id_admit_slot", :dynamic_growth,
                "Record growth retains the native TLSF allocator. Retired slots are reused first; failed append rejects admission and registry destruction releases retained capacity after callback drain.";
                operation="append", response=Ignore,
                minimum_matches=1, maximum_matches=1),
            ReviewedAllocationPolicy(
                "native-staging-index-growth",
                "src/view/native/accessibility/action_adapter.odin",
                "adapter_index_input", :dynamic_growth,
                "Staging lookup retains its independent native TLSF allocator across clear/reserve. Growth failure rejects staging before accepted mappings change; initialization failure or close/drain destroys the table.";
                operation="reserve", response=Ignore,
                minimum_matches=1, maximum_matches=1),
            ReviewedAllocationPolicy(
                "native-registry-owned-tables",
                "src/accessibility/native_storage.odin",
                "native_id_registry_allocate", :custom,
                "Reusable mapping records and both lookup tables belong to the native TLSF domain. Initialization failure releases partial tables; close/drain destroys the registry. Slots recycle but numeric IDs never do.";
                operation="make", allocator_source="allocator",
                certainty=:definite, response=Ignore,
                minimum_matches=3, maximum_matches=3),
            ReviewedAllocationPolicy(
                "native-publication-graph-scratch",
                "src/accessibility/publication.odin",
                "control_tree_validate_graph", :custom,
                "Iterative ancestry scratch uses the candidate publication's TLSF owner and is deleted before validation returns.";
                operation="make", target="[]int", allocator_source="allocator",
                certainty=:definite, response=Ignore,
                minimum_matches=1, maximum_matches=1),
            ReviewedAllocationPolicy(
                "native-publication-owned-content",
                "src/accessibility/publication.odin",
                "control_tree_allocate", :custom,
                "Controls, copied UTF-8, character widths, and word metadata belong to immutable native TLSF generations. Failure destroys candidates; display collection frees retired content only after callback leases release.";
                operation="make", allocator_source="allocator",
                certainty=:definite, response=Ignore,
                minimum_matches=4, maximum_matches=4),
            ReviewedAllocationPolicy(
                "native-publication-owned-relations",
                "src/accessibility/publication.odin",
                "control_tree_allocate_relations", :custom,
                "Child IDs, offsets, counts, and ID lookup belong to the immutable native generation. Candidate failure or display collection after lease drain releases all backing.";
                operation="make", allocator_source="allocator",
                certainty=:definite, response=Ignore,
                minimum_matches=4, maximum_matches=4),
            ReviewedAllocationPolicy(
                "native-publication-lease",
                "src/accessibility/publication.odin",
                "protected_publish_controls", :custom,
                "Display publication allocates one native TLSF lease per changed generation. Callbacks only borrow/release; display collection frees descriptors after readers drain.";
                operation="new", target="Control_Publication_Lease",
                allocator_source="allocator", certainty=:definite, response=Ignore,
                minimum_matches=1, maximum_matches=1),
            ReviewedAllocationPolicy(
                "native-projection-workspace",
                "src/view/native/accessibility/action_adapter.odin",
                "adapter_projection_workspace", :custom,
                "Display-only projection scratch belongs to the native TLSF domain. Borrowed semantic strings are cleared after copying; replacement and close/drain release backing.";
                operation="make", target="[]Adapter_Control_Input",
                allocator_source="allocator", certainty=:definite, response=Ignore,
                minimum_matches=1, maximum_matches=1),
            ReviewedAllocationPolicy(
                "native-staging-index",
                "src/view/native/accessibility/action_adapter.odin",
                "adapter_prepare_memory", :custom,
                "Reusable qualified-identity staging lookup belongs to the independent native TLSF domain and is released on initialization failure or drained teardown.";
                operation="make", target="map[portable.Qualified_Identity]int",
                allocator_source="allocator", certainty=:definite, response=Ignore,
                minimum_matches=1, maximum_matches=1),
            ReviewedAllocationPolicy(
                "native-staging-owned-buffers",
                "src/view/native/accessibility/action_adapter.odin",
                "adapter_prepare_staging", :custom,
                "Staged controls and staged/committed IDs grow transactionally in the native TLSF domain. Borrowed strings clear after submission; failures, replacement, and drained teardown release backing.";
                operation="make", allocator_source="allocator",
                certainty=:definite, response=Ignore,
                minimum_matches=3, maximum_matches=3),
            # Tree projection records, indexes, and staging use its owned TLSF pool.
            ReviewedAllocationPolicy(
                "ui-membership-order-workspace",
                "src/view/ui/model/membership.odin",
                "ui_membership_reserve", :custom,
                "Destination indexes grow atomically in the display popup's TLSF domain; prior backing is released on replacement, reused across openings and destroyed with the display owner.";
                operation="make", target="[]int", allocator_source="allocator",
                certainty=:definite, response=Ignore,
                minimum_matches=1, maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-projection-prepared-rows",
                "src/view/ui/model/tree_projection_storage.odin",
                "ui_tree_projection_reserve_prepared_rows",
                :custom,
                "Independent frame and scratch row buffers grow in the projection's TLSF domain; replacement frees old backing and projection destruction releases both buffers.";
                operation="make",
                target="[]Ui_Tree_Prepared_Row",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-projection-motion-branches",
                "src/view/ui/model/tree_projection_storage.odin",
                "ui_tree_projection_reserve_motion",
                :custom,
                "Reusable branch motion belongs to the projection's TLSF owner; failed growth preserves prior storage and replacement or destruction frees it.";
                operation="make",
                target="[]Ui_Tree_Branch_Motion",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-projection-reorder-rows",
                "src/view/ui/model/tree_projection_storage.odin",
                "ui_tree_projection_reserve_reorder",
                :custom,
                "Sampled reorder rows reuse projection-owned TLSF capacity and are released on replacement or projection destruction.";
                operation="make",
                target="[]Ui_Tree_Reorder_Row",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-projection-traversal-frames",
                "src/view/ui/model/tree_projection_storage.odin",
                "ui_tree_projection_reserve_traversal",
                :custom,
                "Synchronous layout and motion walks reuse projection-owned TLSF frames rather than recursive stack storage; replacement and destruction release the backing.";
                operation="make",
                target="[]Ui_Tree_Traversal_Frame",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-library-search-visibility",
                "src/view/ui/model/library_search_storage.odin",
                "library_search_reserve_ids",
                :custom,
                "Accepted and staged visibility IDs use the display search state's TLSF owner; failed growth preserves accepted state and shutdown destroys both reusable buffers.";
                operation="make",
                target="[]uuid.Identifier",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-projection-order-workspace",
                "src/view/ui/model/tree_projection_storage.odin",
                "ui_tree_projection_reserve_order_workspace",
                :custom,
                "The reusable ordering workspace belongs to the projection's TLSF owner and is released on growth or projection destruction.";
                operation="make",
                target="[]int",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-projection-pointer-table",
                "src/view/ui/model/tree_projection_storage.odin",
                "ui_tree_projection_resize_tables",
                :custom,
                "The dense pointer table belongs to the projection's TLSF owner and is replaced transactionally on growth or released on projection destruction.";
                operation="make",
                target="[]^Ui_Tree_Item",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-projection-uuid-index",
                "src/view/ui/model/tree_projection_storage.odin",
                "ui_tree_projection_resize_tables",
                :custom,
                "The UUID index belongs to the projection's TLSF owner and is rebuilt transactionally on growth or released on projection destruction.";
                operation="make",
                target="[]Ui_Tree_Index_Slot",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-projection-stable-node",
                "src/view/ui/model/tree_projection_storage.odin",
                "ui_tree_projection_make_node",
                :custom,
                "Each stable tree node is independently allocated from the projection's TLSF owner and freed when its placement is retired or the projection is destroyed.";
                operation="new",
                target="Ui_Tree_Item",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-exchange-runtime-owner",
                "src/view/sharing/exchange_runtime.odin",
                "exchange_runtime_ensure",
                :custom,
                "The single coordinator runtime is allocated from the UI state's same-lifetime arena owner; shutdown joins work and destroys staged storage before retiring the owner.";
                operation="new",
                target="sharingmodel.Exchange_Runtime",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-staged-document-collections",
                "src/sharing/model.odin",
                "staged_document_init",
                :custom,
                "The bounded collection table uses the caller's exchange arena during production imports; initialization failure destroys the arena, and cancel or joined completion retires the whole staged document.";
                operation="make",
                target="[]Staged_Collection",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-staged-document-entries",
                "src/sharing/model.odin",
                "staged_document_init",
                :custom,
                "The bounded entry table uses the caller's exchange arena during production imports; initialization failure destroys the arena, and cancel or joined completion retires the whole staged document.";
                operation="make",
                target="[]Staged_Entry",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-staged-document-seen-ids",
                "src/sharing/model.odin",
                "staged_document_init",
                :custom,
                "The bounded seen-ID table uses the caller's exchange arena during production imports; initialization failure destroys the arena, and cancel or joined completion retires the whole staged document.";
                operation="make",
                target="[]string",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-exchange-staged-document",
                "src/view/sharing/exchange_memory.odin",
                "exchange_memory_prepare_import",
                :custom,
                "The staged document is allocated in the exchange-owned import arena, remains valid through parsing and resolution, and is reclaimed with the arena after worker join or on initialization failure.";
                operation="new",
                target="sharing.Staged_Document",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-exchange-parser-byte-buffers",
                "src/view/sharing/exchange_memory.odin",
                "exchange_memory_prepare_import",
                :custom,
                "The bounded record, JSON scratch, and note-block byte buffers are allocated once in the exchange-owned import arena and reclaimed together after worker join, cancellation, or failed initialization.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=3,
                maximum_matches=3),
            ReviewedAllocationPolicy(
                "sharing-exchange-resolved-collections",
                "src/view/sharing/exchange_memory.odin",
                "exchange_memory_prepare_import",
                :custom,
                "The fixed-capacity resolved-collection table uses the exchange-owned import arena and is reclaimed with staged parsing state after worker join or on failure.";
                operation="make",
                target="[]sharingmodel.Exchange_Resolved_Collection",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-exchange-resolved-entries",
                "src/view/sharing/exchange_memory.odin",
                "exchange_memory_prepare_import",
                :custom,
                "The fixed-capacity resolved-entry table uses the exchange-owned import arena and is reclaimed with staged parsing state after worker join or on failure.";
                operation="make",
                target="[]sharingmodel.Exchange_Resolved_Entry",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-exchange-entry-map",
                "src/view/sharing/exchange_memory.odin",
                "exchange_memory_prepare_import",
                :custom,
                "The bounded entry-to-plan index uses the exchange-owned import arena and is reclaimed with staged parsing state after worker join or on failure.";
                operation="make",
                target="[]int",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-exchange-import-plan",
                "src/view/sharing/exchange_runtime.odin",
                "exchange_runtime_allocate_plan",
                :custom,
                "The exact-sized import plan is allocated beside its staged source in the exchange-owned arena and remains valid through the joined persistence task; exchange cleanup retires both together.";
                operation="new",
                target="userdata.Collection_Import_Plan",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-exchange-import-plan-collections",
                "src/view/sharing/exchange_runtime.odin",
                "exchange_runtime_allocate_plan",
                :custom,
                "The exact-sized collection plan array uses the exchange-owned arena, is borrowed read-only by the joined persistence task, and is reclaimed with the staged import.";
                operation="make",
                target="[]userdata.Import_Plan_Collection",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-exchange-import-plan-entries",
                "src/view/sharing/exchange_runtime.odin",
                "exchange_runtime_allocate_plan",
                :custom,
                "The exact-sized entry plan array uses the exchange-owned arena, is borrowed read-only by the joined persistence task, and is reclaimed with the staged import.";
                operation="make",
                target="[]userdata.Import_Plan_Entry",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "sharing-exchange-test-arena-probe",
                "src/view/sharing/exchange_memory_test.odin",
                "exchange_memory_commit_releases_staged_arena",
                :custom,
                "The test-only byte probe uses the exchange arena to verify that bulk destruction reclaims arbitrary arena allocations; the fixture destroys the arena immediately after the assertion.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-projection-node-label",
                "src/view/ui/model/tree_projection_storage.odin",
                "ui_tree_projection_make_node",
                :custom,
                "A node's copied canonical label shares the projection's TLSF owner and is freed with its stable node.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "collection-head-name-replacement",
                "src/collections/heads.odin",
                "apply_collection_name_mutation",
                :custom,
                "Mandatory name bytes use the Set TLSF owner; replacement allocates before retiring the old name, and Set destruction frees the accepted name.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-custom-head-staging",
                "src/view/ui/library/collections.odin",
                "tree_projection_stage_custom_heads",
                :custom,
                "Detached head staging uses the projection TLSF owner; the table is freed after commit or rollback and nodes transfer only on commit.";
                operation="make",
                target="[]^viewmodel.Ui_Tree_Item",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-custom-entry-reconcile-staging",
                "src/view/ui/library/custom_entries.odin",
                "tree_projection_reconcile_add_custom",
                :custom,
                "Detached custom-entry staging uses the projection TLSF owner; the table is freed after commit or rollback and nodes transfer only on commit.";
                operation="make",
                target="[]^viewmodel.Ui_Tree_Item",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "ui-tree-projection-reconcile-staging",
                "src/view/ui/library/tree_panel.odin",
                "tree_projection_reconcile_publish_missing",
                :custom,
                "The detached-node staging table uses the projection's TLSF owner and is explicitly freed after commit or rollback.";
                operation="make",
                target="[]^viewmodel.Ui_Tree_Item",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ReviewedAllocationPolicy(
                "test-ui-tree-projection-pool-exhaustion",
                "src/view/ui/tree_favorites_test.odin",
                "tree_favorites_test_allocate_until_failure",
                :custom,
                "The test deliberately consumes the projection's TLSF pool and frees each block before restoring the original backing allocator.";
                operation="make",
                target="[]u8",
                allocator_source="allocator",
                certainty=:definite,
                response=Ignore,
                minimum_matches=1,
                maximum_matches=1),
            ]),
    ReportSettings(
        BaseSettings.report.color,
        BaseSettings.report.warning_limit,
        BaseSettings.report.report_limit;
        staging_maximum_response=Ignore,
        reviewed_diagnostics=ReviewedDiagnosticPolicy[
            ReviewedDiagnosticPolicy(
                "sqlite-validator-authorizer-native-abi",
                "ODIN-PARAMETERS-WARN",
                "tools/sqlite_validator/guards.odin",
                "authorize",
                "SQLite requires the six-parameter authorizer callback ABI; the validator must preserve that native signature to deny external database access."),
            ReviewedDiagnosticPolicy(
                "display-root-matching-context-release",
                "ODIN-ALLOCATION-CONTEXT",
                "src/view/shutdown.odin",
                "allocator-pass",
                "The display owner releases its root directly through the allocating display context; the saved Julia callback allocator is not its owner. A tracking-allocator regression test verifies this pairing without caching or relaying an allocator."),
            ReviewedDiagnosticPolicy(
                "publication-failing-allocator-runtime-callback",
                "ODIN-PARAMETERS-WARN",
                "src/accessibility/publication_test.odin",
                "publication_fail_allocate",
                "Seven parameters implement the runtime allocator callback ABI for deterministic native publication allocation failure."),
            ReviewedDiagnosticPolicy(
                "tree-projection-failing-allocator-runtime-callback",
                "ODIN-PARAMETERS-WARN",
                "src/view/ui/tree_favorites_test.odin",
                "tree_projection_test_failing_allocator",
                "The seven parameters are required by the runtime allocator callback ABI so the test allocator can forward releases exactly."),
            ReviewedDiagnosticPolicy(
                "bridge-standard-julia-callback-wrapper",
                "ODIN-UNREACHABLE-PROCEDURE",
                "src/bridge/host/animations.odin",
                "call_julia_callback1",
                "Intentional standard Julia-caller shape retained to clarify the typed callback convention."),
            ReviewedDiagnosticPolicy(
                "julia-platform-host-symbol-cache",
                "JULIA-NONCONST-GLOBAL",
                "src/julia/bridge/common.jl",
                "HOST_SYMBOL_CACHE",
                "Platform-dependent host symbol resolution is cached for the process lifetime in this unique bridge boundary."),
        ],
        reviewed_initializer_types=ReviewedInitializerPolicy[]),
    AnalysisExtension[SdlBoundaryExtension()],
    default_duplicate_code_settings(),
    default_resource_lifetime_settings(),
    default_security_settings(),
    default_coverage_settings(),
    default_documentation_settings(),
    CallRootSettings([
        CallRootEntryPoint(
            "odin-bridge:invoke_with_exception_diagnostics", :julia,
            "invoke_with_exception_diagnostics",
            "src/bridge/host/bootstrap.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:init_euclid_scripts", :julia, "init_euclid_scripts",
            "src/bridge/host/bootstrap.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:invoke_generation_harness_scenario", :julia,
            "invoke_generation_harness_scenario",
            "src/bridge/host/animation_selection.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:is_euclid_runtime_host", :julia,
            "is_euclid_runtime_host",
            "src/bridge/host/runtime_service.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:global_euclid_loop", :julia, "global_euclid_loop",
            "src/bridge/host/bootstrap.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_start_session", :julia,
            "terminal_host_start_session",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_startup_banner", :julia,
            "terminal_host_startup_banner",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_close_session", :julia,
            "terminal_host_close_session",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_ingest_evaluation", :julia,
            "terminal_host_ingest_evaluation",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_ingest_active_operation_outcome", :julia,
            "terminal_host_ingest_active_operation_outcome",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_ingest_active_operation_progress", :julia,
            "terminal_host_ingest_active_operation_progress",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_pump_wait_ns", :julia, "terminal_host_pump_wait_ns",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_shutdown", :julia, "terminal_host_shutdown",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_take_evaluation", :julia,
            "terminal_host_take_evaluation",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_ingest_completion_preview", :julia,
            "terminal_host_ingest_completion_preview",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_ingest_completion_candidates", :julia,
            "terminal_host_ingest_completion_candidates",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_take_completion", :julia,
            "terminal_host_take_completion",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_ingest_highlight", :julia,
            "terminal_host_ingest_highlight",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_take_highlight", :julia,
            "terminal_host_take_highlight",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_take_session_lifecycle", :julia,
            "terminal_host_take_session_lifecycle",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_ingest_tick_stream_configuration", :julia,
            "terminal_host_ingest_tick_stream_configuration",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_ingest_tick_pulse", :julia,
            "terminal_host_ingest_tick_pulse",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "odin-bridge:terminal_host_take_tick_stream", :julia,
            "terminal_host_take_tick_stream",
            "src/bridge/host/terminal_callbacks.odin resolves this symbol through jl_get_function"),
        CallRootEntryPoint(
            "analysis-extension:sdl-extension_api_version", :julia,
            "extension_api_version", "tools/sdl_boundary_analysis.jl",
            "The analyzer invokes this SDL boundary method through Base.invokelatest"),
        CallRootEntryPoint(
            "analysis-extension:sdl-extension_rules", :julia,
            "extension_rules", "tools/sdl_boundary_analysis.jl",
            "The analyzer invokes this SDL boundary method through Base.invokelatest"),
        CallRootEntryPoint(
            "analysis-extension:sdl-extension_phases", :julia,
            "extension_phases", "tools/sdl_boundary_analysis.jl",
            "The analyzer invokes this SDL boundary method through Base.invokelatest")],
        ReviewedImportPolicy[]),
    BaseSettings.odin_spacing,
    SQLiteValidationSettings(
        runner=SQLiteRunnerSettings([joinpath(".build", "sqlite-validator",
            Sys.iswindows() ? "sqlite-validator.exe" : "sqlite-validator")]),
        cases=euclid_sqlite_validation_cases(),
        require_coverage=true))
