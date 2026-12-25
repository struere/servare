export type BenchMode = 'interpreted' | 'native';

export interface WorkloadMeta {
	id: string;
	label: string;
	description: string;
}

export interface LibraryMeta {
	id: string;
	displayName: string;
	notes: string;
}

export interface RivalRow {
	lib: string;
	displayName: string;
	mode: BenchMode;
	workload: string;
	rounds: number;
	median_ms: number;
	mean_ms: number;
	min_ms: number;
	max_ms: number;
	status: 'ok' | 'skip';
}

export interface CsvDownload {
	filename: string;
	href: string;
	label: string;
	description: string;
	rows: number;
	bytes: number;
}

export interface BenchmarksData {
	version: string;
	repoUrl: string;
	date: string;
	lune: string;
	luneblox: string;
	rounds: number;
	workloads: WorkloadMeta[];
	libraries: LibraryMeta[];
	rows: RivalRow[];
	downloads: CsvDownload[];
}

export interface QuickStartTab {
	id: string;
	label: string;
	title: string;
	code: string;
}

export interface QuickStartData {
	tabs: QuickStartTab[];
	lead: string;
}
