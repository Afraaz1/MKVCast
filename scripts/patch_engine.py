"""Rewrites one expression in AetherEngine 7.87.0 that Xcode 26 gives up on type-checking.

usage: patch_engine.py path/to/checkouts/AetherEngine
It is in the engine's benchmark code and does the same as before. Xcode 27 compiles it either way.
"""
import os, sys

path = os.path.join(sys.argv[1], "Sources/AetherEngine/Diagnostics/PerFrameBenchmark.swift")
old = """            [UInt8(nal.count >> 24 & 0xFF), UInt8(nal.count >> 16 & 0xFF), UInt8(nal.count >> 8 & 0xFF),
             UInt8(nal.count & 0xFF)] + nal
"""
new = """            withUnsafeBytes(of: UInt32(nal.count).bigEndian) { [UInt8]($0) } + nal
"""
source = open(path).read()
if new not in source:
    assert source.count(old) == 1, "AetherEngine changed; check whether this patch is still needed"
    source = source.replace(old, new).replace("return nals.flatMap { nal in", "return nals.flatMap { (nal: [UInt8]) -> [UInt8] in")
    os.chmod(path, 0o644)
    with open(path, "w") as file:
        file.write(source)
print("Patched", path)
