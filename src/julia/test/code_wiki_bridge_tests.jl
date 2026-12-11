if !isdefined(Main, :CodeWiki)
    include("../../../tools/code_wiki.jl")
end

using .CodeWiki
using Test

"""Build a minimal bridge export symbol payload for testing."""
function bridge_test_export(; name="ping", parameter_type="i32", return_type="i32")
    symbol = DocumentationSymbol(
        language=:odin, stable_id="odin:bridge:exported_abi_procedure:$name",
        package_id="odin:bridge", name=name, qualified_name="bridge.$name",
        declaration_kind=:exported_abi_procedure,
        signature="$name :: proc(value: $parameter_type) -> $return_type {...}",
        doc_markdown="Odin boundary documentation.", source_path="src/bridge/abi.odin",
        source_line=4, exported_abi_name=name)
    return CodeWiki.BridgeOdinExport(
        abi_name=name, signature=symbol.signature, parameter_types=[parameter_type],
        return_type=return_type, doc_markdown=symbol.doc_markdown,
        source_path=symbol.source_path, source_line=symbol.source_line, symbol=symbol)
end

"""Build a minimal bridge call-site payload for testing."""
function bridge_test_call(; name="ping", parameter_type="Int32", return_type="Int32")
    symbol = DocumentationSymbol(
        language=:julia, stable_id="julia:Bridge:function:$name",
        package_id="julia:Bridge", name=name, qualified_name="Bridge.$name",
        declaration_kind=:function, signature="$name(value)",
        doc_markdown="Julia wrapper documentation.", source_path="src/julia/bridge.jl",
        source_line=4)
    return CodeWiki.BridgeJuliaCall(
        abi_name=name, wrapper_name=name, wrapper_signature=symbol.signature,
        abi_signature="$name(value::$parameter_type)::$return_type",
        parameter_types=[parameter_type], return_type=return_type,
        doc_markdown=symbol.doc_markdown, source_path=symbol.source_path,
        source_line=symbol.source_line, symbol=symbol)
end

@testset "Odin ABI signature parsing" begin
    parts = CodeWiki.parse_odin_abi_signature(
        "notify :: proc(^core.Euclid_General_State, u64) {...}")
    @test parts.parameter_types == ["^core.Euclid_General_State", "u64"]
    @test parts.return_type == "void"
    parts = CodeWiki.parse_odin_abi_signature(
        "select :: proc(branches: shapemodel.Hyperbola_Branches = .Both) -> i32 {...}")
    @test parts.parameter_types == ["shapemodel.Hyperbola_Branches"]
    @test parts.return_type == "i32"
    anonymous = CodeWiki.parse_odin_abi_signature(
        "select :: proc(shapemodel.Hyperbola_Branches = .Both) -> i32 {...}")
    @test anonymous.parameter_types == parts.parameter_types
    selection_export = bridge_test_export(parameter_type="shapemodel.Hyperbola_Branches")
    @test length(CodeWiki.pair_bridge_records(
        [selection_export], [bridge_test_call()])) == 1
end

@testset "harness-only exports are not the public animation bridge" begin
    exported = bridge_test_export()
    exported.symbol.source_path = "src/harness/content_notice.odin"
    package = DocumentationPackage(
        language=:odin, stable_id="odin:harness", display_name="harness",
        source_root="src/harness", symbols=[exported.symbol])
    @test isempty(CodeWiki.extract_odin_bridge_exports([package]))
end

@testset "bridge pairing and drift" begin
    exported = bridge_test_export()
    first_call = bridge_test_call()
    second_call = bridge_test_call()
    pairs = CodeWiki.pair_bridge_records([exported], [first_call, second_call])

    @test length(pairs) == 1
    @test length(only(pairs).julia_calls) == 2
    @test exported.symbol.related_symbol_ids == ["bridge:ping"]
    @test_throws ErrorException CodeWiki.pair_bridge_records(
        [exported], BridgeJuliaCall[])
    @test_throws ErrorException CodeWiki.pair_bridge_records(
        [exported], [bridge_test_call(parameter_type="Cfloat")])
    identity_export = bridge_test_export(
        parameter_type="Animation_Value_Abi_Identity")
    identity_call = bridge_test_call(parameter_type="AnimationValueIdentityABI")
    @test length(CodeWiki.pair_bridge_records(
        [identity_export], [identity_call])) == 1
    path_export = bridge_test_export(
        parameter_type="Animation_Implementation_Path_Metadata")
    path_call = bridge_test_call(
        parameter_type="AnimationImplementationPathMetadata")
    @test length(CodeWiki.pair_bridge_records(
        [path_export], [path_call])) == 1
    vector_export = bridge_test_export(parameter_type="Vector3")
    vector_call = bridge_test_call(parameter_type="NTuple{3,Cfloat}")
    @test length(CodeWiki.pair_bridge_records(
        [vector_export], [vector_call])) == 1
    @test length(CodeWiki.pair_bridge_records(
        [bridge_test_export(parameter_type="scene.Vector3")], [vector_call])) == 1
    @test length(CodeWiki.pair_bridge_records(
        [bridge_test_export(parameter_type="host.Animation_Value_Abi_Identity")],
        [identity_call])) == 1
    @test length(CodeWiki.pair_bridge_records(
        [bridge_test_export(parameter_type="^exercise.Exercise_Query_Input")],
        [bridge_test_call(parameter_type="Ref{ExerciseQueryInputABI}")])) == 1
    @test_throws ErrorException CodeWiki.pair_bridge_records(
        [bridge_test_export(parameter_type="other.Vector3")], [vector_call])
    @test isempty(CodeWiki.pair_bridge_records([exported], BridgeJuliaCall[], ["ping"]))
    @test_throws ErrorException CodeWiki.pair_bridge_records(
        [exported], BridgeJuliaCall[], ["unknown"])

    rendered = CodeWiki.render_bridge_page(pairs)
    @test rendered == CodeWiki.render_bridge_page(pairs)
    @test occursin("# Odin-Julia Bridge", rendered)
    @test occursin("## `ping`", rendered)
    @test occursin("ping(value::Int32)::Int32", rendered)
    @test occursin(exported.signature, rendered)
end

@testset "live bridge extraction" begin
    repository_root = abspath(joinpath(@__DIR__, "..", "..", ".."))
    packages = CodeWiki.extract_default_wiki_packages(repository_root)
    pairs = extract_bridge_pairs(packages, repository_root)

    @test length(pairs) == 134
    @test sum(length(pair.julia_calls) for pair in pairs) == 145
    @test all(name -> any(pair -> pair.abi_name == name, pairs),
        ("shape_create_parabola", "shape_create_hyperbola",
            "set_parabola_tool_geometry", "set_hyperbola_tool_geometry",
            "shape_get_orientation", "shape_set_orientation",
            "publish_exercise_header", "hide_exercise_header",
            "begin_exercise_query", "poll_exercise_query", "cancel_exercise_query",
            "begin_user_exercise_operation", "poll_user_exercise_operation",
            "cancel_user_exercise_operation",
            "acknowledge_active_operation_outcome",
            "submit_active_polygon_trace", "animation_recording_begin",
            "animation_recording_prepare", "animation_recording_commit",
            "animation_recording_cancel", "animation_recording_rollback_shape",
            "animation_recording_close", "animation_recording_save",
            "animation_recording_status", "animation_recording_take_result",
            "animation_recording_retire", "animation_recording_playback_request",
            "animation_recording_playback_status",
            "animation_recording_playback_activate",
            "animation_recording_playback_cancel"))
    @test first(pairs).abi_name < last(pairs).abi_name
    @test all(pair -> !isempty(pair.odin_export.doc_markdown), pairs)
    @test all(pair -> all(call -> !isempty(call.doc_markdown), pair.julia_calls), pairs)
end