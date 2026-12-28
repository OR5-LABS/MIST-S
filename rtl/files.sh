# sourced by the scripts: K = directory of the scalar core, F = all RTL files of the core in compile order
K=shared/mist_es/rtl; F=$K/mist_es_pkg.sv; for m in alu branch csr decode immgen muldiv pmp regfile regfile_ecc rvc core; do F="$F $K/mist_es_$m.sv"; done
F="$F rtl/mist_s_cap.sv rtl/mist_s_core.sv"
