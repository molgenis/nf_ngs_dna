process multiqc {

	publishDir "${samples.flatten().find{ it.projectResultsDir }.projectResultsDir}", mode: 'copy', pattern: "multiqc_report.html"
	publishDir "${samples.flatten().find{ it.projectResultsDir }.projectResultsDir}", mode: 'copy', pattern: "multiqc_data"
	
	input:
	val(samples)

	output:
	tuple path("multiqc_report.html"), path ("multiqc_data")

	shell:
	'''
		pathToScript="${EBROOTNF_NGS_DNA}/scripts"
		ml purge
		ml multiqc/1.35-GCCcore-11.3.0
		if	multiqc "!{samples.flatten().find{ it.multiqcFolder }.multiqcFolder}" -o .
		then	
			python "${pathToScript}/createStatsFile.py" > "multiqc_data/stats.tsv"
		else
			echo "not right"
		fi
	'''
}