module EuclidTestCache

using TOML
include("input_fingerprint.jl")
using .EuclidInputFingerprint: fingerprint_sysimage_inputs, sysimage_toolchain_identity

const CACHE_SCHEMA = 1
const CACHE_INPUTS = [
    "src/julia", "src/content", "tools/code_wiki.toml",
    "tools/julia_test_reporter.jl", "tools/test/fixtures/legacy_search_corpus.jl",
    "tools/test_runner.jl", "tools/test_cache.jl", "tools/input_fingerprint.jl",
    "tools/build_config.jl", "tools/analysis/Project.toml",
]

"""Collect all files affecting the Julia test run in stable relative-path order."""
function julia_test_input_paths(root::String)
    paths = String[]
    for relative in CACHE_INPUTS
        path = joinpath(root, relative)
        if isdir(path)
            for (directory, _, names) in walkdir(path), name in names
                push!(paths, joinpath(directory, name))
            end
        elseif isfile(path)
            push!(paths, path)
        else
            error("Missing Julia test input: $path")
        end
    end
    tools = joinpath(root, "tools")
    append!(paths, [joinpath(tools, name) for name in readdir(tools)
        if startswith(name, "code_wiki") && endswith(name, ".jl")])
    analysis_manifest = joinpath(tools, "analysis", "Manifest.toml")
    isfile(analysis_manifest) && push!(paths, analysis_manifest)
    sort!(paths; by=path -> replace(relpath(path, root), '\\' => '/'))
    return paths
end

"""Include Julia-related process configuration in the test runtime identity."""
function julia_test_identity()
    keys = sort!([key for key in Base.keys(ENV) if startswith(key, "JULIA_")])
    environment = join([repr(key) * "=" * repr(ENV[key]) for key in keys], ";")
    return sysimage_toolchain_identity() * ";exe=$(Base.julia_cmd().exec[1]);" * environment
end

"""Compute the content identity of all known Julia test inputs."""
function julia_test_fingerprint(root::String)
    return fingerprint_sysimage_inputs(
        julia_test_input_paths(root), root; identity=julia_test_identity())
end

"""Return a valid cached test count, or nothing for an absent or invalid stamp."""
function cached_test_count(path::String, fingerprint::String)
    isfile(path) || return nothing
    metadata = try
        TOML.parsefile(path)
    catch error
        error isa TOML.ParserError || rethrow()
        return nothing
    end
    get(metadata, "schema", nothing) === CACHE_SCHEMA || return nothing
    get(metadata, "fingerprint", nothing) == fingerprint || return nothing
    count = get(metadata, "tests", nothing)
    return count isa Int && !(count isa Bool) && count > 0 ? count : nothing
end

"""Atomically replace the single successful-run stamp in its owning directory."""
function write_test_stamp(path::String, fingerprint::String, count::Int)
    mkpath(dirname(path))
    mktemp(dirname(path)) do temporary, io
        TOML.print(io, Dict(
            "schema" => CACHE_SCHEMA, "fingerprint" => fingerprint, "tests" => count))
        close(io)
        Base.Filesystem.rename(temporary, path)
    end
end

"""Return whether this invocation must execute rather than reuse a Julia test run."""
function bypass_cache(force::Bool)
    ci = lowercase(strip(get(ENV, "CI", "")))
    return force || !(ci in ("", "0", "false"))
end

end
