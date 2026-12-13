# handy-computer/parakeet-ultra-gguf at a pinned HF revision (CC-BY-4.0,
# base model moondream/parakeet-ultra). Fixed-output downloads.
{ fetchurl }:
let
  rev = "39eeb55181f0d354fd934f06e92fd8d5037fed8e";
  mk = quant: sha256: fetchurl {
    name = "parakeet-ultra-${quant}.gguf";
    url = "https://huggingface.co/handy-computer/parakeet-ultra-gguf/resolve/${rev}/parakeet-ultra-${quant}.gguf";
    inherit sha256;
  };
in {
  q8_0 = mk "Q8_0" "0n8a58phs8swjm5xyrlynyskpf0j1nsrdwwx32gpfn4j3rv5jyh0";
  q5_k_m = mk "Q5_K_M" "15y9c62lw6vl4w56jlly38vy1lp6jrb3kzwjir3bp8s74lbxiqzn";
  q4_k_m = mk "Q4_K_M" "1ybbci3rka8r1hwaq37d055nqf1cajpgg3l1l7caz9vij1gpm6y6";
}
