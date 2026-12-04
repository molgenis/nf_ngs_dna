#!/bin/bash

set -o pipefail
set -eu
rawdata=$(basename "!{params.samplesheet}" '.csv') 


lines=()
lines=( $(awk 'BEGIN {FS=","}{if (NR>1){print $2"|"$7}}' "fastq_list.csv" | sort | uniq) )

declare -a sampleSheetColumnNames=()
declare -A sampleSheetColumnOffsets=()
declare    sampleSheetFieldIndex
declare    sampleSheetFieldValueCount

IFS="," read -r -a sampleSheetColumnNames <<< "$(head -1 !{params.samplesheet})"
for (( offset = 0 ; offset < ${#sampleSheetColumnNames[@]} ; offset++ ))
do
	columnName="${sampleSheetColumnNames[${offset}]}"
	sampleSheetColumnOffsets["${columnName}"]="${offset}"

done

if [[ -n "${sampleSheetColumnOffsets['build']+isset}" ]]; then
	buildIDFieldIndex=$((${sampleSheetColumnOffsets['build']} + 1))
fi

ref=$(awk -v b=${buildIDFieldIndex} 'BEGIN {FS=","}{if (NR>1){print $b}}' "!{params.samplesheet}" | sort -V | uniq)


for line in "${lines[@]}"
do
	sampleId=$(echo "${line}" | awk 'BEGIN {FS="|"}{print $1}')
	captKit=$(echo "${line}" | awk 'BEGIN {FS="|"}{print $2}')
	mkdir -p "!{params.resultsDir}/${rawdata}/Analysis/${sampleId}"
	if [[ "${ref}" == 'GRCh38' ]]
	then
		refDir="!{params.reference_GRCh38}"
		bedfile="/staging/development/bed/ncbiRefSeq_hg38_2022-10-28_exons_slop_50bp_MANE_COMPLETED_inclGHRregions.merged.bed"
	elif [[ "${ref}" == 'PanGen38' ]]
	then
		refDir="!{params.reference_PanGen38}"
		bedfile="/staging/development/bed/ncbiRefSeq_hg38_2022-10-28_exons_slop_50bp_MANE_COMPLETED_inclGHRregions.merged.bed"
	elif [[ "${ref}" == 'CHM13' ]]
	then
		refDir="!{params.reference_PanGenCHM13}"
		bedfile="/staging/development/bed/ncbiRefSeq_hg38_2022-10-28_exons_slop_50bp_MANE_COMPLETED_inclGHRregions.merged.bed"
	else
		refDir="!{params.referenceDir}"
		bedfile="/staging/development/bed/${captKit}.bed"
	fi
	echo -e "${bedfile}" > "!{params.resultsDir}/${rawdata}/Analysis/bedfile.txt"
	if [[ "${captKit}" == *"Targeted"* ]]
	then
		"/opt/dragen/!{params.dragenVersion}/bin/dragen" -f \
			--enable-map-align-output true \
			--enable-bam-indexing true \
			--watchdog-active-timeout 360 -r "${refDir}" \
			--intermediate-results-dir "!{params.intermediateDir}/${rawdata}/" \
			--output-directory "!{params.resultsDir}/${rawdata}/Analysis/${sampleId}" \
			--output-file-prefix "${sampleId}" \
			--trim-adapter-read1 "/opt/dragen/!{params.dragenVersion}/config/adapter_sequences.fasta" \
			--trim-adapter-read2 "/opt/dragen/!{params.dragenVersion}/config/adapter_sequences.fasta" \
			--trim-min-quality 20 \
			--trim-min-length 20 \
			--read-trimmers polyg,quality,adapter \
			--soft-read-trimmers none \
			--enable-duplicate-marking true \
			--fastq-list fastq_list.csv \
			--fastq-list-sample-id "${sampleId}" \
			--enable-variant-caller true \
			--vc-enable-vcf-output true \
			--vc-emit-ref-confidence GVCF \
			--vc-ml-enable-recalibration false \
			--vc-target-bed "${bedfile}" \
			--qc-coverage-region-1 "${bedfile}" \
			--qc-coverage-reports-1 cov_report \
			--enable-sv true \
			--enable-cnv true \
			--cnv-target-bed "${bedfile}" \
			--cnv-enable-self-normalization false \
			--cnv-filter-duplicate-alignments false \
			--cnv-enable-gcbias-correction false \
			--cnv-min-mapq 20 \
			--cnv-count-mapq-zero true \
			--repeat-genotype-enable true \
			--vc-enable-gatk-acceleration false \
			--high-coverage-support-mode 'true'


		case_counts="!{params.resultsDir}/${rawdata}/Analysis/${sampleId}/${sampleId}.target.counts.gz"
		files=(/staging/development/PanelOfNormal_CNV/targetCounts/*target.counts.gz)
		if [[ -e "${files[0]}" ]]; then
			first_pon="${files[0]}"
		else
			echo "No CNV files found, exit"
			exit 1
		fi	

		# header and put cnv-filter-duplicate-alignments to 0
		zgrep "^#" "${case_counts}" | sed 's/cnv-filter-duplicate-alignments=1/cnv-filter-duplicate-alignments=0/g' > 'case_header.txt'

		# get data 
		zgrep -v "^#" "${case_counts}" > 'case_data.txt'

		# match PoN regions with case
		zgrep -v "^#" "${first_pon}" | awk -F'\t' 'NR==FNR{c[FNR]=$5; d[FNR]=$6; next} {print $1"\t"$2"\t"$3"\t"$4"\t"c[FNR]"\t"d[FNR]}' 'case_data.txt' - > 'case_data_matched.txt'

		# put everything together
		cat case_header.txt case_data_matched.txt | gzip > "${case_counts}.fixed.gz"
		mv "${case_counts}.fixed.gz" "${case_counts}"

		#clean up tmp files
		rm 'case_header.txt' 'case_data.txt' 'case_data_matched.txt'
		## CNV Refinement
		"/opt/dragen/!{params.dragenVersion}/bin/dragen" -f \
			-r "${refDir}" \
			--output-directory "!{params.resultsDir}/${rawdata}/Analysis/${sampleId}/" \
			--output-file-prefix "${sampleId}" \
			--enable-map-align false \
			--enable-cnv true \
			--cnv-target-bed "${bedfile}" \
			--cnv-input "!{params.resultsDir}/${rawdata}/Analysis/${sampleId}/${sampleId}.target.counts.gz" \
			--cnv-enable-self-normalization false \
			--cnv-normals-list "!{params.cnvNormalsList}" \
			--cnv-enable-gcbias-correction false \
			--cnv-enable-ref-calls false \
			--cnv-segmentation-mode hslm \
			--cnv-max-percent-zero-samples 100 \
			--cnv-max-percent-zero-targets 100 \
			--cnv-target-factor-threshold 0

	else
		"/opt/dragen/!{params.dragenVersion}/bin/dragen" -f \
			--enable-map-align-output true \
			--enable-bam-indexing true \
			--watchdog-active-timeout 360 -r "${refDir}" \
			--intermediate-results-dir "!{params.intermediateDir}/${rawdata}/" \
			--output-directory "!{params.resultsDir}/${rawdata}/Analysis/${sampleId}" \
			--output-file-prefix "${sampleId}" \
			--trim-adapter-read1 "/opt/dragen/!{params.dragenVersion}/config/adapter_sequences.fasta" \
			--trim-adapter-read2 "/opt/dragen/!{params.dragenVersion}/config/adapter_sequences.fasta" \
			--trim-min-quality 20 \
			--trim-min-length 20 \
			--read-trimmers polyg,quality,adapter \
			--soft-read-trimmers none \
			--enable-duplicate-marking true \
			--fastq-list fastq_list.csv \
			--fastq-list-sample-id "${sampleId}" \
			--enable-variant-caller true \
			--vc-enable-vcf-output true \
			--vc-emit-ref-confidence GVCF \
			--vc-ml-enable-recalibration false \
			--vc-target-bed "${bedfile}" \
			--qc-coverage-region-1 "${bedfile}" \
			--qc-coverage-reports-1 cov_report \
			--enable-sv true \
			--enable-cnv true \
			--cnv-enable-self-normalization false \
			--repeat-genotype-enable true \
			--vc-enable-gatk-acceleration false \
			--cnv-segmentation-mode hslm \
			--cnv-target-factor-threshold 0.05

	fi
done
