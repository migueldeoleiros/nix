# transcribe.cpp v0.6.0 (MIT, handy-computer; ggml vendored in-tree).
# CPU only, SSE4.2 baseline (no AVX/AVX2/FMA/F16C) for the Celeron 1007U.
{ stdenv, lib, fetchFromGitHub, cmake }:
stdenv.mkDerivation {
  pname = "transcribe-cpp";
  version = "0.6.0";
  src = fetchFromGitHub {
    owner = "handy-computer";
    repo = "transcribe.cpp";
    rev = "fcdf11ce393741db1bf7a84c9d3b6d74c6684866"; # v0.6.0
    hash = "sha256-ExSBAUURQoSt5wpiyPzTqJWJgsoa3u36v8/FHhbw3nY=";
  };
  nativeBuildInputs = [ cmake ];
  cmakeFlags = [
    "-DCMAKE_BUILD_TYPE=Release"
    "-DTRANSCRIBE_X86_CONSERVATIVE=ON"
    "-DGGML_NATIVE=OFF"
    "-DGGML_SSE42=ON"
    "-DGGML_AVX=OFF" "-DGGML_AVX2=OFF" "-DGGML_FMA=OFF" "-DGGML_F16C=OFF" "-DGGML_BMI2=OFF"
    "-DGGML_AVX512=OFF" "-DGGML_AVX_VNNI=OFF"
    "-DGGML_CCACHE=OFF"
    "-DTRANSCRIBE_METAL=OFF" "-DTRANSCRIBE_VULKAN=OFF" "-DTRANSCRIBE_CUDA=OFF" "-DTRANSCRIBE_HIP=OFF"
    "-DTRANSCRIBE_BUILD_TESTS=OFF"
    "-DTRANSCRIBE_BUILD_EXAMPLES=ON"
    "-DTRANSCRIBE_BUILD_SHARED=OFF"
    "-DTRANSCRIBE_USE_OPENMP=OFF"
  ];
  # The CLI is not covered by the upstream install rules.
  postInstall = ''
    install -Dm755 $(find . -name transcribe-cli -type f | head -1) $out/bin/transcribe-cli
  '';
  meta = {
    description = "C/C++ speech-to-text (GGUF, ggml) CLI";
    homepage = "https://github.com/handy-computer/transcribe.cpp";
    license = lib.licenses.mit;
    mainProgram = "transcribe-cli";
  };
}
