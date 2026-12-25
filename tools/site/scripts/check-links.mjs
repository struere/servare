#!/usr/bin/env node
// Checks the built site (Astro outDir, `public/` in the repository root):
// every expected page exists, and every internal link of every page points at a
// file that exists and, when it has a #fragment, at an id that exists on it.

import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SITE_DIR = path.resolve(fileURLToPath(new URL('../', import.meta.url)));
const PUBLIC_DIR = path.resolve(process.argv[2] ?? path.join(SITE_DIR, '../../public'));

const EXPECTED_ROUTES = [
	'index.html',
	'getting-started/index.html',
	'api/index.html',
	'migrating/index.html',
	'benchmarks/index.html',
	'design/index.html',
	'changelog/index.html',
];

const EXTERNAL = /^(?:[a-z][a-z0-9+.-]*:|\/\/)/i;
const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: '\u00a0' };

function unescapeHtml(text) {
	return text.replace(/&(?:#(\d+)|#x([0-9a-f]+)|([a-z]+));/gi, (whole, dec, hex, name) => {
		if (dec) return String.fromCodePoint(Number(dec));
		if (hex) return String.fromCodePoint(parseInt(hex, 16));
		return ENTITIES[name.toLowerCase()] ?? whole;
	});
}

function walk(dir, out = []) {
	for (const name of readdirSync(dir)) {
		const abs = path.join(dir, name);
		if (statSync(abs).isDirectory()) walk(abs, out);
		else out.push(abs);
	}
	return out;
}

function safeDecode(text) {
	try {
		return decodeURIComponent(text);
	} catch {
		return text;
	}
}

function collectIds(html) {
	const ids = new Set();
	const body = html.replace(/<(script|style)\b[^>]*>[\s\S]*?<\/\1>/gi, '').replace(/<!--[\s\S]*?-->/g, '');
	for (const tag of body.matchAll(/<[a-z][^>]*>/gi)) {
		for (const attr of tag[0].matchAll(/\s(?:id|name)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))/gi)) {
			const raw = attr[1] ?? attr[2] ?? attr[3];
			ids.add(unescapeHtml(raw));
		}
	}
	return { ids, body };
}

function collectHrefs(body) {
	const hrefs = [];
	for (const tag of body.matchAll(/<a\b[^>]*>/gi)) {
		const m = /\shref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))/i.exec(tag[0]);
		if (m) hrefs.push(unescapeHtml(m[1] ?? m[2] ?? m[3]));
	}
	return hrefs;
}

function routeOf(rel) {
	if (rel === 'index.html') return '/';
	if (rel.endsWith('/index.html')) return `/${rel.slice(0, -'index.html'.length)}`;
	return `/${rel}`;
}

function main() {
	if (!existsSync(PUBLIC_DIR) || !statSync(PUBLIC_DIR).isDirectory()) {
		console.error(`check-links: ${PUBLIC_DIR} does not exist; run the build first`);
		process.exit(1);
	}

	const files = walk(PUBLIC_DIR).map((abs) => path.relative(PUBLIC_DIR, abs).split(path.sep).join('/'));
	const fileSet = new Set(files);
	const htmlFiles = files.filter((f) => f.endsWith('.html'));

	const broken = [];
	const report = (source, href, reason) => broken.push({ source, href, reason });

	for (const route of EXPECTED_ROUTES) {
		if (!fileSet.has(route)) report('(site)', route, 'expected page is missing');
	}

	const pages = new Map();
	for (const rel of htmlFiles) {
		const html = readFileSync(path.join(PUBLIC_DIR, rel), 'utf8');
		const { ids, body } = collectIds(html);
		pages.set(rel, { ids, hrefs: collectHrefs(body) });
	}

	let internalLinks = 0;
	let anchors = 0;

	for (const [rel, page] of pages) {
		const base = new URL(routeOf(rel), 'http://site.invalid');
		for (const href of page.hrefs) {
			const trimmed = href.trim();
			if (trimmed === '' || EXTERNAL.test(trimmed)) continue;

			let url;
			try {
				url = new URL(trimmed, base);
			} catch {
				report(rel, href, 'not a valid URL');
				continue;
			}
			internalLinks++;

			const pathname = safeDecode(url.pathname);
			const clean = pathname.replace(/^\/+/, '');
			let target = null;
			if (pathname.endsWith('/')) {
				if (fileSet.has(`${clean}index.html`)) target = `${clean}index.html`;
			} else if (fileSet.has(clean)) {
				target = clean;
			} else if (fileSet.has(`${clean}/index.html`)) {
				target = `${clean}/index.html`;
			} else if (fileSet.has(`${clean}.html`)) {
				target = `${clean}.html`;
			}
			if (target === null) {
				report(rel, href, `no file for ${pathname}`);
				continue;
			}

			const fragment = url.hash.replace(/^#/, '');
			if (fragment === '') continue;
			anchors++;
			if (fragment.startsWith(':~:')) continue;
			if (fragment === 'top') continue;
			const targetPage = pages.get(target);
			if (!targetPage) {
				report(rel, href, `${target} is not an HTML page, so it has no #${fragment}`);
				continue;
			}
			if (!targetPage.ids.has(safeDecode(fragment)) && !targetPage.ids.has(fragment)) {
				report(rel, href, `no element with id "${safeDecode(fragment)}" on ${routeOf(target)}`);
			}
		}
	}

	const summary = `check-links: ${pages.size} pages, ${internalLinks} internal links, ${anchors} anchors: ${broken.length} broken`;
	if (broken.length) {
		for (const b of broken) console.error(`  ${b.source} -> ${b.href} -> ${b.reason}`);
		console.error(summary);
		process.exit(1);
	}
	console.log(summary);
}

main();
