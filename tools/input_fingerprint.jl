module EuclidInputFingerprint

using SHA

"""Return the toolchain identity that prevents incompatible image reuse."""
function sysimage_toolchain_identity()
    commit = string(Base.GIT_VERSION_INFO.commit)
    cpu_target = get(ENV, "JULIA_CPU_TARGET", "native")
    return "julia=$(VERSION);commit=$commit;kernel=$(Sys.KERNEL);arch=$(Sys.ARCH);" *
        "cpu_target=$cpu_target"
end

"""Hash named files and toolchain identity using an unambiguous byte framing."""
function fingerprint_sysimage_inputs(
    paths::Vector{String}, root::String; identity::String=sysimage_toolchain_identity())
    framed = IOBuffer()
    identity_bytes = codeunits(identity)
    write(framed, "identity\0", string(length(identity_bytes)), '\0', identity_bytes)
    for path in paths
        relative = replace(relpath(path, root), '\\' => '/')
        contents = read(path)
        write(framed, "file\0", string(ncodeunits(relative)), '\0', relative,
            '\0', string(length(contents)), '\0', contents)
    end
    return bytes2hex(sha256(take!(framed)))
end

end
