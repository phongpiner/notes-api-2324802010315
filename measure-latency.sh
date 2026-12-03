#!/usr/bin/env bash
# Dung: bash measure-latency.sh https://<ten-mien>.vercel.app
# De project nghi ~15 phut roi chay. In 5 gia tri, lan dau va trung binh 4 lan sau.
URL=${1:?Thieu URL, vi du: bash measure-latency.sh https://notes-api-2324802010315.vercel.app}
for i in 1 2 3 4 5; do curl -s -o /dev/null -w "%{time_total}\n" "$URL/"; done | tee /tmp/lat.txt
node -e '
  const v = require("fs").readFileSync("/tmp/lat.txt","utf8").trim().split("\n").map(Number);
  const avg = v.slice(1).reduce((a,b)=>a+b,0)/4;
  console.log("lan dau:", v[0].toFixed(3), "s | trung binh 4 lan sau:", avg.toFixed(3), "s");'
