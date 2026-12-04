import argparse
import glob
import json
import os
import sys


def find_section(obj, sub):
  if isinstance(obj, dict):
    for m in obj.values():
      if isinstance(m, dict) and any(sub in k for k in m):
        return obj
    for v in obj.values():
      res = find_section(v, sub)
      if res:
        return res
  return {}


def main():
  p = argparse.ArgumentParser(
      description=__doc__, formatter_class=argparse.RawTextHelpFormatter
  )
  p.add_argument("-r", "--regex", default=r"^\d+-\d+-\d+")
  p.add_argument("-a", "--analysis-folder", default="multiqc_data/")
  p.add_argument("--debug", action="store_true", default=False)
  p.add_argument("-d", "--delimiter", default="\t")
  p.add_argument("--qc-min20x", type=float, default=0.9)
  p.add_argument(
      "-o", "--output-file", type=argparse.FileType("w"), default=sys.stdout
  )
  p.add_argument("-p", "--pipeline", type=str, default="")
  args = p.parse_args()


  COLUMNS = [
      "sample_name",
      "mean_insert_size",
      "frac_min_20x_coverage",
      "frac_min_100x_coverage",
      "frac_min_500x_coverage",
      "frac_min_1000x_coverage",
      "total_reads",
      "mean_bait_coverage",
      "pct_on_near_bait_pct",
      "on_target_pf_aligned_bases",
      "pct_pf_aligned_bases_off_target",
      "pct_pf_unique_reads",
      "pct_on_bait_bases",
      "pf_unique_reads",
      "pf_unique_aligned_reads",
      "pct_gc"
  ]

  cov_prefix = "qc coverage region 1"
  cov_region = "qc coverage region"

  files = glob.glob(
      os.path.join(args.analysis_folder, "multiqc_data.json"), recursive=True
  )
  assert files, "multiqc_data.json files are not detected"
  rows = []

  for f in files:
    with open(f, encoding="utf-8") as fp:
      root = json.load(fp).get("report_general_stats_data", {})

    map_sec = find_section(root, "Total input reads")
    cov_sec = find_section(root, "average alignment coverage over")

    fastqc_sec = find_section(root, "avg_gc_content_percent")
    assert map_sec  and cov_sec, f"Vereiste secties ontbreken in {f}"

    for sample_name, m_data in map_sec.items():
      c_data = cov_sec.get(sample_name)
      if not c_data:
        continue

      def get_cov(tpl):
        return float(c_data[f"{cov_prefix} {tpl.format(cov_region)}"])

      v20 = get_cov("pct of {} with coverage [20x:inf)") / 100.0
      frac_min_20x_coverage = f"{v20:.4f}"
      frac_min_20x_coverage_check = "PASS" if v20 >= args.qc_min20x else "FAIL"
      f_data = fastqc_sec.get(sample_name, {})

      #total reads
      total_reads = int(m_data["Total input reads"])      
      total_bases = int(m_data["Total bases"])

      mapped_bases = int(m_data["Mapped bases"])
      # pct_aligned_bases_on_target
      pct_aligned_bases_on_target = get_cov("aligned bases in {} pct") / 100.0
      
      # pf_aligned_bases_off_target
      bases_on_target = int(round(mapped_bases * pct_aligned_bases_on_target))
      pf_aligned_bases_off_target = mapped_bases - bases_on_target
      
      # mean bait coverage
      mean_bait_coverage = f"{get_cov('average alignment coverage over {}'):.4f}"
      # pct on near bait 
      pct_on_near_bait_pct = f"{get_cov('aligned bases in {} pct'):.2f}"
      
      # % pct_on_target
      pct_on_target = (float(c_data["target bed aligned bases in target region pct"]) / 100.0)
      on_target_pf_aligned_bases = int(round(mapped_bases * pct_on_target))

      # % PF aligned bases off target (als percentage 0-100)
      pct_pf_aligned_bases_off_target = (f"{100.0 - float(c_data['target bed aligned bases in target region pct']):.2f}")

      # % PF unique reads
      pct_pf_unique_reads = (f"{float(m_data['Number of unique reads (excl. duplicate marked reads) pct']):.2f}")

      # % on bait bases
      pct_on_bait_bases = (f"{float(c_data['target bed aligned bases in target region pct']):.2f}")

      # PF unique reads
      pf_unique_reads = int(m_data["Total input reads"]) - int(m_data["Number of duplicate marked reads"])

      # PF unique aligned reads
      pf_unique_aligned_reads = int(m_data["Number of unique & mapped reads (excl. duplicate marked reads)"])

      # %GC
      pct_gc = (f"{float(f_data['avg_gc_content_percent']):.2f}"
          if "avg_gc_content_percent" in f_data
          else "NA"
      )
      # pct_unique_reads
      pct_unique_reads = pct_pf_unique_reads
      
      # mean insert size
      mean_insert_size = float(m_data["Insert length: mean"])

      frac_min_20x_coverage = (
          f"{get_cov('pct of {} with coverage [20x:inf)') / 100.0:.4f}"
      )
      frac_min_100x_coverage = (
          f"{get_cov('pct of {} with coverage [100x:inf)') / 100.0:.4f}"
      )
      frac_min_500x_coverage = (
          f"{get_cov('pct of {} with coverage [500x:inf)') / 100.0:.4f}"
      )
      frac_min_1000x_coverage = (
          f"{get_cov('pct of {} with coverage [1000x:inf)') / 100.0:.4f}"
      )

      local_vars = locals()
      fields = [str(local_vars[c]) for c in COLUMNS]
      if args.debug:
        print(fields)
      rows.append(fields)

  args.output_file.write(args.delimiter.join(COLUMNS) + "\n")
  for r in rows:
    args.output_file.write(args.delimiter.join(r) + "\n")


if __name__ == "__main__":
  main()