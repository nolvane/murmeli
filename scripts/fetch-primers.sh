#!/usr/bin/env bash
# Downloads the short speech clips Murmeli puts in front of very short dictations (see
# docs/decisions.md, D-13). One clip per language from the FLEURS test set (Google, CC BY 4.0),
# through the FluidInference/fleurs mirror. The files are committed; run this only to recreate them.
set -euo pipefail
cd "$(dirname "$0")/.."
base="https://huggingface.co/datasets/FluidInference/fleurs/resolve/main"
clips=(
  bg:bg_bg/bg_bg_0320 cs:cs_cz/cs_cz_0107 da:da_dk/da_dk_0025 de:de_de/de_de_0200 el:el_gr/el_gr_0293
  en:en_us/en_us_0038 es:es_419/es_419_0006 et:et_ee/et_ee_0891 fi:fi_fi/fi_fi_0839 fr:fr_fr/fr_fr_0237
  hr:hr_hr/hr_hr_0178 hu:hu_hu/hu_hu_0509 it:it_it/it_it_0228 lt:lt_lt/lt_lt_0818 lv:lv_lv/lv_lv_0469
  mt:mt_mt/mt_mt_0575 nl:nl_nl/nl_nl_0083 pl:pl_pl/pl_pl_0030 pt:pt_br/pt_br_0306 ro:ro_ro/ro_ro_0257
  ru:ru_ru/ru_ru_0264 sk:sk_sk/sk_sk_0279 sl:sl_si/sl_si_0084 sv:sv_se/sv_se_0569 uk:uk_ua/uk_ua_0139
)
for clip in "${clips[@]}"; do
  language=${clip%%:*}
  curl -sfL -o "Resources/Primers/$language.wav" "$base/${clip#*:}.wav"
done
echo "Downloaded ${#clips[@]} clips to Resources/Primers"
