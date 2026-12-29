#!/usr/bin/env node
// Builds the generated inputs of the Servare documentation site from the
// repository's own Markdown docs and committed benchmark CSVs (same pipeline
// as Celer and Purgare). Nothing generated is committed; run it before
// `astro dev` or `astro build` (see package.json).

import { copyFileSync, existsSync, mkdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { REPO_URL, withBase } from '../src/lib/site.mjs';

const SITE_DIR = path.resolve(fileURLToPath(new URL('../', import.meta.url)));
const ROOT = path.resolve(SITE_DIR, '../..');
const BLOB_URL = `${REPO_URL}/blob/main/`;
const TREE_URL = `${REPO_URL}/tree/main/`;
const VERBOSE = process.argv.includes('--verbose');

function fail(message) {
	throw new Error(message);
}

function assert(condition, message) {
	if (!condition) fail(message);
}

function readText(rel) {
	const abs = path.join(ROOT, rel);
	assert(existsSync(abs), `missing input file: ${rel}`);
	return readFileSync(abs, 'utf8').replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
}

function ensureDir(abs) {
	mkdirSync(abs, { recursive: true });
}

function writeOut(abs, text) {
	ensureDir(path.dirname(abs));
	writeFileSync(abs, text.endsWith('\n') ? text : `${text}\n`);
}

function writeJson(rel, data) {
	writeOut(path.join(SITE_DIR, rel), JSON.stringify(data, null, 2));
}

function num(text, what) {
	const value = Number(String(text).replace(/,/g, ''));
	assert(Number.isFinite(value), `${what}: "${text}" is not a number`);
	return value;
}

// ---------------------------------------------------------------------------
// Markdown structure (fence-aware, matching Celer)
// ---------------------------------------------------------------------------

const FENCE = /^(\s*(?:>\s?)*)(`{3,}|~{3,})(.*)$/;
const HEADING = /^ {0,3}(#{1,6})[ \t]+(.+?)[ \t]*$/;

function classify(lines) {
	const kinds = new Array(lines.length);
	let open = null;
	for (let i = 0; i < lines.length; i++) {
		const m = FENCE.exec(lines[i]);
		if (!open) {
			if (m && !(m[2][0] === '`' && m[3].includes('`'))) {
				open = { ch: m[2][0], len: m[2].length };
				kinds[i] = 'open';
			} else {
				kinds[i] = 'text';
			}
		} else if (m && m[2][0] === open.ch && m[2].length >= open.len && m[3].trim() === '') {
			open = null;
			kinds[i] = 'close';
		} else {
			kinds[i] = 'code';
		}
	}
	assert(open === null, 'unterminated code fence');
	return kinds;
}

function headingsOf(lines) {
	const kinds = classify(lines);
	const out = [];
	for (let i = 0; i < lines.length; i++) {
		if (kinds[i] !== 'text') continue;
		const m = HEADING.exec(lines[i]);
		if (m) out.push({ index: i, level: m[1].length, text: m[2].replace(/\s+#+\s*$/, '').trim() });
	}
	return out;
}

function headingPlainText(text) {
	return text
		.replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1')
		.replace(/\[([^\]]*)\]\([^)]*\)/g, '$1')
		.replace(/`/g, '')
		.replace(/[*]/g, '')
		.replace(/<[^>]+>/g, '');
}

function slugify(text) {
	return headingPlainText(text)
		.toLowerCase()
		.replace(/[^\p{L}\p{M}\p{N}\p{Pc}\- ]/gu, '')
		.replace(/ /g, '-');
}

function slugSetOf(markdown) {
	const seen = new Map();
	const slugs = new Set();
	for (const h of headingsOf(markdown.split('\n'))) {
		const base = slugify(h.text);
		const count = seen.get(base) ?? 0;
		seen.set(base, count + 1);
		slugs.add(count === 0 ? base : `${base}-${count}`);
	}
	return slugs;
}

function trimBlank(lines) {
	let a = 0;
	let b = lines.length;
	while (a < b && lines[a].trim() === '') a++;
	while (b > a && lines[b - 1].trim() === '') b--;
	return lines.slice(a, b);
}

function section(markdown, level, matcher, label) {
	const lines = markdown.split('\n');
	const heads = headingsOf(lines);
	const found = heads.filter((h) => h.level === level && (typeof matcher === 'string' ? h.text === matcher : matcher(h.text)));
	assert(found.length === 1, `expected exactly one ${'#'.repeat(level)} section "${label ?? matcher}", found ${found.length}`);
	const head = found[0];
	const next = heads.find((h) => h.index > head.index && h.level <= level);
	const end = next ? next.index : lines.length;
	return { title: head.text, level, body: trimBlank(lines.slice(head.index + 1, end)).join('\n') };
}

function stripH1(markdown, file) {
	const lines = markdown.split('\n');
	let first = 0;
	while (first < lines.length && lines[first].trim() === '') first++;
	assert(/^# \S/.test(lines[first] ?? ''), `${file} does not start with a "# Title" line`);
	const rest = lines.slice(first + 1);
	const others = headingsOf(rest).filter((h) => h.level === 1);
	assert(others.length === 0, `${file} has a second level-1 heading: "${others[0]?.text}"`);
	return trimBlank(rest).join('\n');
}

function fencedBlocks(markdown) {
	const lines = markdown.split('\n');
	const kinds = classify(lines);
	const blocks = [];
	let current = null;
	for (let i = 0; i < lines.length; i++) {
		if (kinds[i] === 'open') {
			current = { info: FENCE.exec(lines[i])[3].trim(), lines: [], start: i };
		} else if (kinds[i] === 'code') {
			current.lines.push(lines[i]);
		} else if (kinds[i] === 'close') {
			blocks.push({ info: current.info, code: current.lines.join('\n'), start: current.start, end: i });
			current = null;
		}
	}
	return { blocks, lines };
}

// ---------------------------------------------------------------------------
// Link rewriting
// ---------------------------------------------------------------------------

const SITE_ROUTES = {
	'docs/API.md': '/api/',
	'docs/DESIGN.md': '/design/',
	'docs/MIGRATING.md': '/migrating/',
	'CHANGELOG.md': '/changelog/',
};

const FRIENDLY_LABELS = {
	'docs/API.md': 'the API reference',
	'docs/DESIGN.md': 'the design notes',
	'docs/MIGRATING.md': 'the migration guide',
	'CHANGELOG.md': 'the changelog',
};

const slugCache = new Map();
function slugsOfFile(rel) {
	if (!slugCache.has(rel)) slugCache.set(rel, slugSetOf(readText(rel)));
	return slugCache.get(rel);
}

const rewrittenLinks = [];

function rewriteTarget(raw, ctx) {
	if (/^(?:https?:|mailto:|tel:)/i.test(raw) || raw.startsWith('//')) return raw;

	if (raw.startsWith('#')) {
		const anchor = raw.slice(1);
		if (anchor) {
			assert(slugsOfFile(ctx.srcFile).has(anchor), `${ctx.srcFile}: link "${raw}" points at a heading that does not exist`);
		}
		return ctx.anchorBase ? `${withBase(ctx.anchorBase)}${raw}` : raw;
	}

	const hash = raw.indexOf('#');
	const rel = hash < 0 ? raw : raw.slice(0, hash);
	const anchor = hash < 0 ? '' : raw.slice(hash + 1);
	assert(rel !== '', `${ctx.srcFile}: empty link target "${raw}"`);
	assert(!/^[a-z][a-z0-9+.-]*:/i.test(rel), `${ctx.srcFile}: unsupported link scheme in "${raw}"`);

	const resolved = path.posix.normalize(path.posix.join(path.posix.dirname(ctx.srcFile), decodeURI(rel)));
	assert(!resolved.startsWith('..') && !path.posix.isAbsolute(resolved), `${ctx.srcFile}: link "${raw}" leaves the repository`);
	const abs = path.join(ROOT, resolved);
	assert(existsSync(abs), `${ctx.srcFile}: link "${raw}" points at ${resolved}, which does not exist`);

	const route = SITE_ROUTES[resolved];
	if (route) {
		if (anchor) assert(slugsOfFile(resolved).has(anchor), `${ctx.srcFile}: link "${raw}" points at "#${anchor}", which is not a heading of ${resolved}`);
		return anchor ? `${withBase(route)}#${anchor}` : withBase(route);
	}

	const isDir = statSync(abs).isDirectory();
	return `${isDir ? TREE_URL : BLOB_URL}${resolved}${anchor ? `#${anchor}` : ''}`;
}

const LINK = /(!?)\[((?:[^\[\]]|\[[^\]]*\])*)\]\(\s*(<[^>]*>|[^)\s]*)(\s+(?:"[^"]*"|'[^']*'))?\s*\)/g;

function maskCode(line) {
	const spans = [];
	let out = '';
	let i = 0;
	while (i < line.length) {
		if (line[i] !== '`') {
			out += line[i++];
			continue;
		}
		let n = 0;
		while (line[i + n] === '`') n++;
		let found = -1;
		let j = i + n;
		while (j < line.length) {
			const k = line.indexOf('`', j);
			if (k < 0) break;
			let m = 0;
			while (line[k + m] === '`') m++;
			if (m === n) {
				found = k;
				break;
			}
			j = k + m;
		}
		if (found < 0) {
			out += line.slice(i, i + n);
			i += n;
		} else {
			spans.push(line.slice(i, found + n));
			out += `\u0000${spans.length - 1}\u0000`;
			i = found + n;
		}
	}
	return { out, spans };
}

function unmask(text, spans) {
	return text.replace(/\u0000(\d+)\u0000/g, (_, k) => spans[Number(k)]);
}

function rewriteLinksInLine(line, ctx) {
	const { out, spans } = maskCode(line);
	const replaced = out.replace(LINK, (match, bang, label, rawTarget, title, offset) => {
		let target = rawTarget;
		if (target.startsWith('<')) target = target.slice(1, -1);
		if (bang) {
			assert(/^(?:https?:|data:)/i.test(target), `${ctx.srcFile}: relative image "${target}" is not supported`);
			return match;
		}
		const next = rewriteTarget(target, ctx);
		if (next === target) return match;

		let text = unmask(label, spans);
		const bare = target.split('#')[0];
		const normalized = path.posix.normalize(path.posix.join(path.posix.dirname(ctx.srcFile), bare));
		if (text.trim() === bare && FRIENDLY_LABELS[normalized]) {
			let friendly = FRIENDLY_LABELS[normalized];
			const prefix = out.slice(0, offset).replace(/^\s*(?:[-*+]\s+|>\s*|\d+\.\s+)*/, '');
			if (prefix === '' || /[.!?]\s+$/.test(prefix)) friendly = friendly[0].toUpperCase() + friendly.slice(1);
			text = friendly;
		}
		rewrittenLinks.push(`${ctx.srcFile}: ${target} -> ${next}  [${text}]`);
		return `[${text}](${next}${title ?? ''})`;
	});
	return unmask(replaced, spans);
}

function transform(markdown, ctx) {
	const lines = markdown.split('\n');
	const kinds = classify(lines);
	const shift = ctx.shift ?? 0;
	for (let i = 0; i < lines.length; i++) {
		if (kinds[i] === 'open') {
			const m = FENCE.exec(lines[i]);
			const words = m[3].trim().split(/\s+/);
			if (words[0] === 'lua') {
				words[0] = 'luau';
				lines[i] = `${m[1]}${m[2]}${words.join(' ')}`;
			}
		} else if (kinds[i] === 'text') {
			const h = HEADING.exec(lines[i]);
			if (h && shift !== 0) {
				const level = h[1].length + shift;
				assert(level >= 1 && level <= 6, `${ctx.srcFile}: heading "${h[2]}" would move to level ${level}`);
				lines[i] = `${'#'.repeat(level)} ${h[2]}`;
			}
			lines[i] = rewriteLinksInLine(lines[i], ctx);
		}
	}
	return lines.join('\n');
}

function plainText(markdown) {
	return markdown
		.replace(/\[([^\]]*)\]\([^)]*\)/g, '$1')
		.replace(/`/g, '')
		.replace(/\s+/g, ' ')
		.trim();
}

function frontmatter({ title, description, template, toc }) {
	const lines = ['---', `title: ${JSON.stringify(title)}`, `description: ${JSON.stringify(description)}`];
	if (template) lines.push(`template: ${template}`);
	lines.push('editUrl: false');
	if (toc) lines.push(`tableOfContents: { minHeadingLevel: ${toc.min}, maxHeadingLevel: ${toc.max} }`);
	lines.push('---', '');
	return lines.join('\n');
}

function assertMdxSafe(name, text) {
	const lines = text.replace(/^---\n[\s\S]*?\n---\n/, '').split('\n');
	const kinds = classify(lines);
	lines.forEach((line, i) => {
		if (kinds[i] !== 'text') return;
		if (/^\s*(?:import\s|<\/?[A-Z][A-Za-z]*[\s/>])/.test(line)) return;
		const prose = maskCode(line).out;
		assert(!/[{}<]/.test(prose), `${name}:${i + 1}: raw "{", "}" or "<" in MDX prose: ${line.trim()}`);
	});
}

// ---------------------------------------------------------------------------
// Data: benchmarks.json & quickstart.json
// ---------------------------------------------------------------------------

function parseCsv(text, file) {
	const lines = text.trim().split('\n');
	assert(lines.length > 1, `${file} is empty`);
	const header = lines[0].split(',');
	return lines.slice(1).map((line, n) => {
		const cells = line.split(',');
		assert(cells.length === header.length, `${file}: line ${n + 2} has ${cells.length} fields, expected ${header.length}`);
		return Object.fromEntries(header.map((name, i) => [name, cells[i]]));
	});
}

function readVersion() {
	const m = /\bVERSION\s*=\s*"([^"]+)"/.exec(readText('src/init.luau'));
	assert(m, 'src/init.luau has no VERSION = "..."');
	return m[1];
}

const WORKLOADS = [
	{ id: 'array_concat_3x32', label: 'Array.concat (3 × 32)', description: '4,000 concatenations of three frozen 32-element arrays.' },
	{ id: 'array_push_4_onto_64', label: 'Array.push (4 onto 64)', description: '5,000 immutable appends of 4 values onto a 64-element array.' },
	{ id: 'array_map_64', label: 'Array.map (64)', description: '4,000 maps doubling every element of a 64-element array.' },
	{ id: 'array_filter_64', label: 'Array.filter (64)', description: '4,000 filters selecting even numbers from a 64-element array.' },
	{ id: 'array_slice_32_of_128', label: 'Array.slice (32 of 128)', description: '10,000 slices extracting the middle 32 elements of a 128-element array.' },
	{ id: 'array_remove_index_64', label: 'Array.removeIndex (64)', description: '6,000 removals of the middle element from a 64-element array.' },
	{ id: 'array_flatten_3lvl_64', label: 'Array.flatten (3-level, 64)', description: '2,500 full flattens of a 3-level nested tree containing 64 leaves.' },
	{ id: 'dict_merge_3x16_none', label: 'Dict.merge (3 × 16 + None)', description: '3,000 merges of three 16-key dictionaries including None key deletions.' },
	{ id: 'dict_merge_deep_state', label: 'Dict.mergeDeep (state tree)', description: '2,000 deep merges patching one nested modal inside a 9-branch state tree.' },
	{ id: 'dict_set_noop_sharing', label: 'Dict.set (no-op sharing)', description: '20,000 immutable sets writing an already-equal value (structural sharing check).' },
	{ id: 'set_intersect_256x8', label: 'Set.intersection (256 × 8)', description: '5,000 intersections of a 256-item set with an 8-item set.' },
	{ id: 'equals_deep_state', label: 'equalsDeep (state tree)', description: '2,000 deep structural comparisons of two identical 9-branch state trees.' },
];

const LIBRARIES = [
	{ id: 'Servare', displayName: 'Servare', notes: 'Single-file --!native, structural sharing, table.create/move C fast paths, single-buffer flatten, O(min) sets, cycle-safe deep ops.' },
	{ id: 'Sift', displayName: 'Sift', notes: 'Popular Cryo successor: vararg table packs, always-clone mutators, recursive temp-table flatten, O(|first|) set intersection.' },
	{ id: 'Cryo', displayName: 'Cryo', notes: 'Legacy Roblox immutable library: unsized tables, ipairs/pairs loops; no Set, slice, flatten, mergeDeep, or equalsDeep.' },
	{ id: 'Llama', displayName: 'Llama', notes: 'Immutable collections library: Lua copy loops, recursive temp-table flatten, no structural sharing on no-ops.' },
	{ id: 'TableUtil', displayName: 'TableUtil', notes: 'Sleitnick general table helper: fast Map/Filter/Copy, but no None sentinel, Set module, mergeDeep, or deep path updates.' },
];

function buildBenchmarks(version) {
	const meta = JSON.parse(readText('benchmarks/results/rivals.meta.json'));
	// The version that was measured, which can be older than the release.
	assert(/^\d+\.\d+\.\d+$/.test(meta.version), `rivals.meta.json: version "${meta.version}" is not x.y.z`);

	const csvRel = 'benchmarks/results/rivals.csv';
	const csvText = readText(csvRel);
	const rawRows = parseCsv(csvText, csvRel);

	const rows = rawRows.map((r, n) => {
		assert(['interpreted', 'native'].includes(r.mode), `${csvRel} row ${n + 2}: unknown mode "${r.mode}"`);
		const libMeta = LIBRARIES.find((l) => l.id === r.lib);
		assert(libMeta, `${csvRel} row ${n + 2}: unknown lib "${r.lib}"`);
		assert(WORKLOADS.some((w) => w.id === r.workload), `${csvRel} row ${n + 2}: unknown workload "${r.workload}"`);
		const ok = r.status === 'ok';
		return {
			lib: r.lib,
			displayName: libMeta.displayName,
			mode: r.mode,
			workload: r.workload,
			rounds: num(r.rounds, `${csvRel} row ${n + 2} rounds`),
			median_ms: ok ? num(r.median_ms, `${csvRel} row ${n + 2} median_ms`) : 0,
			mean_ms: ok ? num(r.mean_ms, `${csvRel} row ${n + 2} mean_ms`) : 0,
			min_ms: ok ? num(r.min_ms, `${csvRel} row ${n + 2} min_ms`) : 0,
			max_ms: ok ? num(r.max_ms, `${csvRel} row ${n + 2} max_ms`) : 0,
			status: ok ? 'ok' : 'skip',
		};
	});

	const okRows = rows.filter((r) => r.status === 'ok');
	const roundSet = new Set(okRows.map((r) => r.rounds));
	assert(roundSet.size === 1, `${csvRel}: inconsistent rounds`);
	for (const w of WORKLOADS) {
		for (const mode of ['interpreted', 'native']) {
			assert(
				okRows.some((r) => r.lib === 'Servare' && r.mode === mode && r.workload === w.id),
				`${csvRel}: missing Servare ${mode} row for ${w.id}`
			);
		}
	}

	const dstCsv = path.join(SITE_DIR, 'public/data/rivals.csv');
	ensureDir(path.dirname(dstCsv));
	copyFileSync(path.join(ROOT, csvRel), dstCsv);
	const csvStat = statSync(dstCsv);

	return {
		version,
		measuredVersion: meta.version,
		repoUrl: REPO_URL,
		date: meta.date,
		lune: meta.lune,
		luneblox: meta.luneblox,
		rounds: [...roundSet][0],
		workloads: WORKLOADS,
		libraries: LIBRARIES,
		rows,
		downloads: [
			{
				filename: 'rivals.csv',
				href: withBase('/data/rivals.csv'),
				label: '5-way immutable collection benchmark (native + interpreted)',
				description: `Median, mean, min, and max milliseconds across 12 workloads for Servare, Sift, Cryo, Llama, and TableUtil (P-core pinned, ${meta.date}).`,
				rows: rawRows.length,
				bytes: csvStat.size,
			},
		],
	};
}

function buildQuickStart(readme) {
	const qs = section(readme, 2, 'Quick start', 'README Quick start').body;
	const heads = headingsOf(qs.split('\n')).filter((h) => h.level === 3);
	assert(heads.length >= 2, 'README Quick start needs at least two ### subsections');

	const tabs = heads.map((h) => {
		const sub = section(qs, 3, h.text, `Quick start / ${h.text}`).body;
		const { blocks } = fencedBlocks(sub);
		assert(blocks.length === 1, `Quick start / ${h.text}: expected 1 code block, found ${blocks.length}`);
		return {
			id: slugify(h.text),
			label: h.text,
			title: `${slugify(h.text)}.luau`,
			code: blocks[0].code,
		};
	});

	const lastLines = qs.split('\n');
	const { blocks } = fencedBlocks(qs);
	const afterLast = trimBlank(lastLines.slice(blocks.at(-1).end + 1)).join('\n');
	return { tabs, lead: plainText(afterLast) };
}

function main() {
	for (const rel of ['src/content/docs', 'src/content/fragments', 'public/data']) {
		rmSync(path.join(SITE_DIR, rel), { recursive: true, force: true });
	}

	const version = readVersion();
	const readme = readText('README.md');
	const api = readText('docs/API.md');
	const design = readText('docs/DESIGN.md');
	const migrating = readText('docs/MIGRATING.md');
	const changelog = readText('CHANGELOG.md');

	const benchmarks = buildBenchmarks(version);
	const quickstart = buildQuickStart(readme);
	writeJson('src/data/benchmarks.json', benchmarks);
	writeJson('src/data/quickstart.json', quickstart);

	const latestRelease = section(changelog, 2, (t) => t.startsWith(`${version} `), `CHANGELOG ${version}`).body;
	writeOut(
		path.join(SITE_DIR, 'src/content/fragments/whats-new.md'),
		transform(latestRelease, { srcFile: 'CHANGELOG.md', anchorBase: '/changelog/' })
	);

	// Verify DESIGN.md's benchmark tables stay in lockstep with benchmarks/results/rivals.csv.
	for (const mode of ['native', 'interpreted']) {
		const heading = mode === 'native' ? /^Native / : /^Interpreted /;
		const sec = section(design, 3, (t) => heading.test(t), `DESIGN.md ${mode} benchmarks`).body;
		for (const w of WORKLOADS) {
			const row = benchmarks.rows.find((r) => r.lib === 'Servare' && r.mode === mode && r.workload === w.id);
			const needle = `**${row.median_ms.toFixed(3)}**`;
			assert(
				sec.includes(needle),
				`docs/DESIGN.md (${mode}) is out of sync with benchmarks/results/rivals.csv: missing ${needle} for ${w.id}`
			);
		}
	}

	// 1. Home page (splash MDX)
	const indexMdx = [
		frontmatter({
			title: 'Immutable collections for Roblox and Luau',
			description: 'Fast, strictly typed immutable arrays, dictionaries, sets, and deep paths for Roblox and Luau.',
			template: 'splash',
		}),
		"import HomeLanding from '../../components/HomeLanding.astro';",
		"import MdFragment from '../../components/MdFragment.astro';",
		"import benchmarks from '../../data/benchmarks.json';",
		"import quickstart from '../../data/quickstart.json';",
		'',
		'<HomeLanding data={benchmarks} quickstart={quickstart}>',
		'\t<MdFragment slot="whats-new" id="whats-new" />',
		'</HomeLanding>',
	].join('\n');
	assertMdxSafe('index.mdx', indexMdx);
	writeOut(path.join(SITE_DIR, 'src/content/docs/index.mdx'), indexMdx);

	// 2. Getting started
	const installBody = section(readme, 2, 'Installing', 'README Installing').body;
	const quickStartBody = section(readme, 2, 'Quick start', 'README Quick start').body;
	const whyBody = section(readme, 2, 'Why Servare', 'README Why Servare').body;
	const gettingStartedMd = [
		frontmatter({
			title: 'Getting started',
			description: 'Install Servare, update state trees with copy-on-write sharing, and work with immutable arrays, dictionaries, and sets.',
		}),
		'## Installing\n\n' + transform(installBody, { srcFile: 'README.md' }),
		'\n## Quick start\n\n' + transform(quickStartBody, { srcFile: 'README.md' }),
		'\n## Why Servare\n\n' + transform(whyBody, { srcFile: 'README.md' }),
		`\n## Next steps\n\n- Read [the API reference](${withBase('/api/')}) for every top-level, \`Array\`, \`Dictionary\`, and \`Set\` helper.\n- Moving from Cryo, Sift, Llama, or TableUtil? See [the migration guide](${withBase('/migrating/')}).\n- Curious how it is built? Read [the design notes](${withBase('/design/')}) or [explore the benchmarks](${withBase('/benchmarks/')}).`,
	].join('\n');
	writeOut(path.join(SITE_DIR, 'src/content/docs/getting-started.md'), gettingStartedMd);

	// 3. API reference
	writeOut(
		path.join(SITE_DIR, 'src/content/docs/api.md'),
		frontmatter({
			title: 'API reference',
			description: 'Every top-level, Array/List, Dictionary/Dict, deep path, and Set helper in Servare.',
		}) + transform(stripH1(api, 'docs/API.md'), { srcFile: 'docs/API.md' })
	);

	// 4. Migrating
	writeOut(
		path.join(SITE_DIR, 'src/content/docs/migrating.md'),
		frontmatter({
			title: 'Migrating to Servare',
			description: 'Side-by-side equivalents and behavioral notes when moving from Cryo, Sift, Llama, or TableUtil.',
		}) + transform(stripH1(migrating, 'docs/MIGRATING.md'), { srcFile: 'docs/MIGRATING.md' })
	);

	// 5. Benchmarks (interactive MDX)
	const benchmarksMdx = [
		frontmatter({
			title: 'Benchmarks',
			description: '5-way P-core pinned benchmarks comparing Servare with Sift, Cryo, Llama, and TableUtil.',
		}),
		"import BenchmarkExplorer from '../../components/BenchmarkExplorer.astro';",
		"import CsvDownloads from '../../components/CsvDownloads.astro';",
		"import benchmarks from '../../data/benchmarks.json';",
		'',
		`Measured on ${benchmarks.date} for Servare v${benchmarks.measuredVersion}, pinned to performance cores over ${benchmarks.rounds} alternating rounds in both \`@native\` (luneblox ${benchmarks.luneblox}, Roblox Server) and Interpreted (lune ${benchmarks.lune}, Roblox Client) Luau.`,
		'',
		'Every workload checks an exact output checksum across all libraries. Servare runs with cycle-safe `equalsDeep`, copy-on-write `mergeDeep`, and `Servare.None` deletion support.',
		'',
		'## Interactive comparison',
		'',
		'<BenchmarkExplorer data={benchmarks} />',
		'',
		'## Raw benchmark data',
		'',
		'<CsvDownloads data={benchmarks} />',
		'',
		'## Reproducing locally',
		'',
		'```powershell',
		'powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 lune run benchmarks/bench.luau --mode interpreted --rounds 11',
		'powershell -NoProfile -ExecutionPolicy Bypass -File benchmarks/pinned.ps1 luneblox run benchmarks/bench.luau --mode native --rounds 11',
		'```',
	].join('\n');
	assertMdxSafe('benchmarks.mdx', benchmarksMdx);
	writeOut(path.join(SITE_DIR, 'src/content/docs/benchmarks.mdx'), benchmarksMdx);

	// 6. Design
	writeOut(
		path.join(SITE_DIR, 'src/content/docs/design.md'),
		frontmatter({
			title: 'Design',
			description: 'Copy-on-write structural sharing, zero-vararg C fast paths, single-buffer flatten, O(min) sets, and cycle-safe deep equality.',
		}) + transform(stripH1(design, 'docs/DESIGN.md'), { srcFile: 'docs/DESIGN.md' })
	);

	// 7. Changelog
	writeOut(
		path.join(SITE_DIR, 'src/content/docs/changelog.md'),
		frontmatter({
			title: 'Changelog',
			description: 'Release history for Servare.',
		}) + transform(stripH1(changelog, 'CHANGELOG.md'), { srcFile: 'CHANGELOG.md' })
	);

	if (VERBOSE && rewrittenLinks.length) {
		for (const l of rewrittenLinks) console.log(`  link: ${l}`);
	}
	console.log(`sync-docs: v${version}, 7 pages, ${benchmarks.rows.length} benchmark rows, ${rewrittenLinks.length} rewritten link(s)`);
}

main();
