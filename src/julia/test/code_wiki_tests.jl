if !isdefined(Main, :CodeWiki)
    include("../../../tools/code_wiki.jl")
end

using .CodeWiki
using Test

const ODIN_DOC_FIXTURE = """package sample
    Package sample owns documented fixture behavior.
$(Char(9))file: sample.odin
$(Char(9))$(Char(9))documented :: proc(value: int) -> bool {...} /* sample:sample.odin!20 */
$(Char(9))$(Char(9))$(Char(9))  Return whether the value is accepted.
$(Char(9))$(Char(9))$(Char(9))
$(Char(9))$(Char(9))$(Char(9))Parameters:
$(Char(9))$(Char(9))$(Char(9))  - value: Candidate value.

$(Char(9))$(Char(9))UNDOCUMENTED :: 4 /* 1!80 */
$(Char(9))$(Char(9))INFERRED := 5 /* 1!100 */
$(Char(9))$(Char(9))QUERY :: `SELECT count(*) FROM records
WHERE value MATCH ?1`


$(Char(9))fullpath:
$(Char(9))$(Char(9))/tmp/sample
$(Char(9))files:
$(Char(9))$(Char(9))sample.odin
"""

@testset "Odin package discovery" begin
    mktempdir() do directory
        mkpath(joinpath(directory, "src", "first"))
        mkpath(joinpath(directory, "src", "excluded", "nested"))
        mkpath(joinpath(directory, "src", "testsupport"))
        write(joinpath(directory, "src", "root.odin"), "package root\n")
        write(joinpath(directory, "src", "first", "first.odin"), "package first\n")
        write(joinpath(directory, "src", "excluded", "nested", "skip.odin"), "package skip\n")
        write(joinpath(directory, "src", "testsupport", "fixture_test.odin"),
            "#+test\npackage fixture\n")
        config = OdinWikiConfig(
            repository_root=directory,
            excluded_roots=["src/excluded"])

        @test discover_odin_packages(config) == ["src", "src/first"]
    end
end

@testset "Odin text documentation parsing" begin
    package = parse_odin_doc(ODIN_DOC_FIXTURE, "src/sample")

    @test package.stable_id == "odin:src:sample"
    @test package.display_name == "sample"
    @test package.doc_markdown == "Package sample owns documented fixture behavior."
    @test package.source_files == ["sample.odin"]
    @test length(package.symbols) == 4

    documented = package.symbols[1]
    @test documented.name == "documented"
    @test documented.declaration_kind == :procedure
    @test documented.signature == "documented :: proc(value: int) -> bool {...}"
    @test documented.doc_markdown ==
        "Return whether the value is accepted.\n\nParameters:\n- value: Candidate value."
    @test documented.visibility == :documented
    @test package.symbols[2].visibility == :all
    @test package.symbols[2].signature == "UNDOCUMENTED :: 4"
    @test package.symbols[3].name == "INFERRED"
    @test package.symbols[3].declaration_kind == :constant
    @test package.symbols[4].signature ==
        "QUERY :: `SELECT count(*) FROM records\nWHERE value MATCH ?1`"

    empty_package = parse_odin_doc(
        "package composition\n\n\tfullpath:\n\t\t/tmp/composition\n" *
        "\tfiles:\n\t\tlink.odin\n", "src/composition")
    @test isempty(empty_package.symbols)
    @test isempty(empty_package.doc_markdown)

    @test_throws ErrorException parse_odin_doc(
        "package broken\n\t\torphan :: proc()", "src/broken")
    @test CodeWiki.strip_odin_location_suffix("value :: 1 /* not a location */") ==
        "value :: 1 /* not a location */"
end

@testset "Odin source enrichment and rendering" begin
    mktempdir() do directory
        source_directory = joinpath(directory, "src", "sample")
        mkpath(source_directory)
        write(joinpath(source_directory, "sample.odin"), """package sample

// Sample package documentation.

@(export)
documented :: proc "c" (value: int) -> bool {
    return value > 0
}
""")
        package = parse_odin_doc(ODIN_DOC_FIXTURE, "src/sample")
        CodeWiki.enrich_odin_source_metadata!(package, directory)

        documented = package.symbols[1]
        @test package.doc_markdown == "Sample package documentation."
        @test documented.source_line == 6
        @test documented.declaration_kind == :exported_abi_procedure
        @test documented.exported_abi_name == "documented"

        rendered = render_odin_package_page(package)
        @test startswith(rendered, "<!-- Generated from source doc comments.")
        @test occursin("# Odin Package `sample`", rendered)
        @test occursin("## C ABI Procedures", rendered)
        @test occursin("Sample package documentation.", rendered)
        @test occursin("[Source](../../../../src/sample/sample.odin#L6)", rendered)
        @test !occursin("UNDOCUMENTED", rendered)
    end
end

@testset "live Odin compiler extraction" begin
    repository_root = abspath(joinpath(@__DIR__, "..", "..", ".."))
    config = OdinWikiConfig(
        repository_root=repository_root,
        excluded_roots=["libs/julia/bindings"])
    packages = discover_odin_packages(config)

    @test "src/core" in packages
    @test !("libs/julia/bindings" in packages)

    package = extract_odin_package(config, "src/view/font/model")
    symbol = only(filter(item -> item.name == "font_weight_rank", package.symbols))
    @test symbol.source_path == "src/view/font/model/styles.odin"
    @test symbol.source_line > 0
    @test occursin("canonical weight ordering", symbol.doc_markdown)

    root_package = extract_odin_package(config, "src")
    @test "odin:src:core" in root_package.child_package_ids

    extracted = CodeWiki.extract_default_wiki_packages(repository_root)
    odin_packages = filter(item -> item.language == :odin, extracted)
    @test sort([package.source_root for package in odin_packages]) == packages
    @test "julia:EuclidLatex" in [package.stable_id for package in extracted]
end