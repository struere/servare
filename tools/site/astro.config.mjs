import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';

export default defineConfig({
	site: process.env.CI_PAGES_URL || 'https://adiont.gitlab.io/iterum/servare',
	outDir: '../../public',
	integrations: [
		starlight({
			title: 'Servare',
			description: 'Fast, strictly typed immutable collections for Roblox and Luau.',
			logo: {
				src: './src/assets/servare-mark.svg',
				alt: 'Servare',
			},
			favicon: '/favicon.svg',
			social: [
				{
					icon: 'gitlab',
					label: 'GitLab',
					href: 'https://gitlab.com/adiont/iterum/servare',
				},
			],
			customCss: [
				'@fontsource/ibm-plex-sans/400.css',
				'@fontsource/ibm-plex-sans/500.css',
				'@fontsource/ibm-plex-sans/600.css',
				'@fontsource/ibm-plex-sans/700.css',
				'@fontsource/ibm-plex-mono/400.css',
				'@fontsource/ibm-plex-mono/500.css',
				'@fontsource/ibm-plex-mono/600.css',
				'./src/styles/custom.css',
			],
			expressiveCode: {
				themes: ['github-dark-default', 'github-light-default'],
				useStarlightUiThemeColors: true,
				styleOverrides: {
					borderRadius: '0.5rem',
					codeFontFamily: "'IBM Plex Mono', ui-monospace, SFMono-Regular, Menlo, Consolas, monospace",
				},
			},
			markdown: {
				processedDirs: ['./src/content/fragments/'],
			},
			sidebar: [
				{
					label: 'Start Here',
					items: [
						{ label: 'Overview', link: '/' },
						{ label: 'Getting started', slug: 'getting-started' },
						{ label: 'Migrating', slug: 'migrating' },
					],
				},
				{
					label: 'Reference',
					items: [{ label: 'API reference', slug: 'api' }],
				},
				{
					label: 'Internals & Data',
					items: [
						{ label: 'Benchmarks', slug: 'benchmarks' },
						{ label: 'Design', slug: 'design' },
						{ label: 'Changelog', slug: 'changelog' },
					],
				},
			],
		}),
	],
});
