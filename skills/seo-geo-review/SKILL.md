---
name: seo-geo-review
description: Audit a website's source repository or live URLs for Google Search SEO and Generative AI Search (GEO/AEO) readiness. Grounded in Google's official Search Essentials, SEO Starter Guide, and AI Optimization Guide, plus empirical rollout and indexation-hygiene heuristics. Use whenever the user asks to review, audit, or improve a site's SEO, GEO, AEO, Google Search visibility, AI Overviews / AI Mode presence, content quality, programmatic SEO rollout pacing, technical structure (SSR, canonical, hreflang, sitemap, robots, JSON-LD), or asks whether tactics like llms.txt, chunking, or schema are worth doing — even if they only say "improve my website for Google/AI search" or share a URL or repo.
---

# SEO & GEO Review

Audit a website — either its **source repository** or **live URLs** (or both) — against Google's official Search Essentials, SEO Starter Guide, and Generative AI Optimization Guide.

The goal is an evidence-backed, prioritized review that separates **what actually drives long-term visibility in Google Search and AI experiences** (non-commodity content, technical crawlability, clear structure, real entity signals, and agent-friendly UX) from **ineffective or risky GEO myths** (`llms.txt` reliance, artificial chunking, query-fan-out page scaling, inauthentic mentions, and schema stuffing).

## Choose the inspection mode

Determine what the user gave you and pick the right inspection path:

- **Mode A — Source Repository** (you have local files): inspect routing, rendering mode (SSR/SSG vs CSR-only), `<head>` metadata builders, canonical/hreflang logic, JSON-LD generators, `robots.txt`, `sitemap.xml`, seed/CMS content, media handling, and interactive forms/tables. Cite exact `file_path:line_number` anchors. Do not claim initial-HTML SSR works from framework config alone — verify actual rendered HTML (via local server/smoke test if permitted) or state clearly that SSR output is unverified in read-only mode.
- **Mode B — Live URL(s)** (you have a public URL): inspect the homepage, key templates, `/robots.txt`, and `/sitemap.xml`, sampling every template type in the sitemap (and all URLs of a dominant type when small, e.g., <=30). Use `WebFetch` (both extracted markdown and `raw=true`), or fall back to `curl -sS -D - -L -A <browser-UA>` when `WebFetch` is unavailable or when you need exact HTTP status codes, redirect chains, and headers. Probe at least one URL with a `Googlebot` UA vs no-UA if WAF/403/430 filtering is suspected. Note that `WebFetch`/`curl` do not execute JavaScript — if raw HTML is an empty shell (`<div id="root"></div>`), flag JavaScript SEO / SSR risk explicitly.
- **Hybrid**: when reviewing a repo that also has a live domain, inspect source first for root causes and verify live output if accessible.

## How to conduct the review

### 1. Orient yourself (site purpose, audience, and business model)

Identify what the site actually does, who its buyers/readers are, what languages/markets it serves, and what conversion actions matter (purchase, sample/quote request, signup, documentation lookup). Without knowing the audience, you cannot tell non-commodity expertise apart from generic filler.

Also note any legitimate commercial or privacy boundaries (for example, B2B suppliers that gate proprietary TDS/pricing behind inquiry rather than publishing raw spreadsheets). Do not recommend exposing sensitive business data just to chase search snippets.

### 2. Evaluate along the Google-aligned criteria

Read [references/google-seo-geo-criteria.md](references/google-seo-geo-criteria.md) and assess the relevant dimensions — skip checks that do not apply to this site type:

1. **Non-Commodity Content & People-First Value (highest leverage)** — Does the site offer first-hand experience, original measurements/photos, real trade-offs, selection logic, and verifiable facts, or does it rely on generic "7 tips" listicles, thin product blurbs, stale news reprints, and placeholder/unfinished notices?
2. **GEO Mythbusting, Spam Guardrails & Rollout Pacing** — Is effort wasted on `llms.txt`, artificial paragraph chunking, or schema bloat? Does the site generate scaled query-fan-out doorway pages or plan to bulk-publish/index large batches of programmatic/data pages at once? Always distinguish **Google official policy** (Scaled Content Abuse, wave-based core/spam updates) from **empirical rollout heuristics** (drip-feeding small high-intent batches reduces launch-spike risk on Google, but never rescues thin content).
3. **Technical Structure, Crawlability & Indexation Hygiene** — Are primary pages indexable in initial HTML, free of conflicting canonical/hreflang signals (especially on filtered `?param=` or localized routes), backed by clean `robots.txt` + `sitemap.xml`, and free of index bloat (leaked draft slugs returning `200`, empty category/filter pages indexed, or low-intent utility pages cluttering the sitemap)?
4. **Entity Consistency, Media & Structured Data** — Are brand/local/product facts consistent across copy, `<title>`, `<meta>`, and JSON-LD? Do images have real `alt` text, explicit dimensions, and priority hints without broken assets or dev disclaimers?
5. **Agentic & Buyer UX** — Can both humans and browser agents parse comparison tables, navigate semantic landmarks, and complete key actions (enquiry, quote, search) cleanly?

Every claim must come from code or fetched responses you actually inspected. Do not fabricate missing pages, metrics, or live traffic results. When recommending rollout pacing or batch indexing, label it explicitly as empirical practitioner guidance rather than an official Google ranking rule.

### 3. Write the review

Use this exact report structure, ordered by impact so the owner knows what to fix first and what to stop doing:

```markdown
# SEO & GEO Review: <site-or-repo-name>

## Verdict
2–3 sentences summarizing overall Google Search & AI search readiness, the biggest moat or bottleneck, and whether the site is technically sound.
**Evidence scope**: State what was inspected (repo only vs. live HTTP/HTML) and any unverified boundaries (e.g., Search Console indexation, unexecuted runtime).

## Priority Findings

### P0 — Indexing, Policy, or Trust Blockers
Issues that block crawling/indexing, will break indexing on deploy (e.g. unguarded `localhost` canonical defaults), trigger spam-policy risk (e.g. scaled thin pages, mass bulk-indexed pSEO shells, leaked indexable draft slugs, empty 200 templates/categories in nav or sitemap), or break buyer trust (e.g. CSR-only blank HTML, unfinished dev disclaimers). Omit if none.

### P1 — Content Moat (Non-Commodity vs. Commodity)
Concrete gaps where generic, stale, or thin content should be replaced with experience-led, first-principles, comparative, or evidence-rich material. State `None found` if already strong.

### P2 — Technical, Entity & Agentic UX Improvements
Semantic HTML, filter/query canonicalization, JSON-LD accuracy, image/media hygiene, comparison tables, and conversion/agent ergonomics. State `None found` if clean.

### P3 — Myths to Ignore / Stop Spending Effort On
Call out any existing or planned GEO "hacks" (`llms.txt` tuning, chunking, schema stuffing, query-fan-out spinning) and explain why Google ignores or penalizes them. If none are present, note briefly that the site avoids them and should keep it that way.

## What Already Works Well
Verified strengths to preserve (with `file:line` or URL evidence).

## Recommended Action Plan
Concrete, sequenced next steps:
1. Immediate fixes (technical / indexation hygiene / copy cleanup)
2. High-leverage content upgrades (what domain facts or real cases are needed from the owner; prioritize commercial-intent pages first)
3. Rollout & measurement loop (Google Search Console verification, clean sitemap submission, GenAI performance report, and staged batch expansion driven by real GSC query/impression data)
```

For every finding, include:
- **Evidence**: exact `file_path:line_number` (repo mode) or URL + observed HTML/header snippet (live mode).
- **Why it matters**: tie directly to how Google Search / RAG grounding / human buyers evaluate the page.
- **Concrete fix**: actionable change, respecting the site's architecture and commercial constraints.
