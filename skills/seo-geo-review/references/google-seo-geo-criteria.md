# Google SEO & Generative AI Search Criteria

Reference criteria grounded in Google Search Central documentation:
- Search Essentials & Spam Policies
- SEO Starter Guide
- Optimizing Your Website for Generative AI Features on Google Search (`ai-optimization-guide`)

Use judgment: evaluate what matters for the site's business model instead of treating every item as a mechanical checkbox.

---

## 1. Non-Commodity Content (The Primary Long-Term Moat)

Google's generative AI features (AI Overviews, AI Mode) rely on core Search ranking plus **Retrieval-Augmented Generation (RAG)** and **Query Fan-Out**. Because grounding pulls from top retrieved pages in the Search index, generic summaries are easily ignored or interchangeable.

### What to look for
- **Unique point of view & first-hand experience**: Does the content reflect real operational expertise (actual failure modes, material/product selection trade-offs, setup nuances, real photographs, empirical comparisons) rather than rewritten Wikipedia summaries?
- **Non-commodity depth vs. commodity fluff**: Flag articles like *"7 Tips for..."*, generic definitions anyone could generate with an LLM, or syndicated third-party news wire reprints that carry zero proprietary insight or timely value.
- **Stale / abandoned signals**: Old dates on the homepage (e.g. news frozen years ago) or visible migration/placeholder notes (*"inherited from old site"*, *"coming soon"*, *"details omitted"*) destroy human and algorithmic trust.
- **Decision-useful structure**: Pages should use clear headings, logical sections, and comparison tables written for human readers — so both buyers and RAG extractors can isolate clear answers without awkward prose.
- **Visual proof**: High-resolution, relevant original images/videos with descriptive `alt` text and context captions outperform stock photos or unlabelled product shots.
- **Commercial boundaries respected**: B2B/industrial sites may legitimately gate proprietary specs (exact batch COAs, pricing tiers, internal CAD/TDS sheets). Good content explains selection mechanics, trade-offs, and *how* to request gated docs without fabricating public numbers.

---

## 2. GEO Mythbusting & Spam-Policy Guardrails

Google explicitly calls out five common "AEO/GEO hacks" as ineffective or actively harmful. Check whether the site wastes effort on them or crosses spam lines:

| Practice | Google Guidance | Review Verdict |
| --- | --- | --- |
| **`llms.txt` / special AI text files** | Google Search ignores `llms.txt` (neither helps nor hurts rankings or AI visibility). | Fine if maintained lightly for other tools; flag if treated as an SEO/GEO strategy or prioritised over real content. |
| **Artificial "Chunking"** | No need to chop prose into micro-paragraphs or isolated Q&A fragments for AI. | Flag unnatural, fragmented copy that hurts human reading flow. |
| **Query Fan-Out page spinning** | Creating separate thin pages for every query variation violates **Scaled Content Abuse** spam policies. | **P0/P1 blocker** if the site auto-generates doorway/tag/keyword-permutation pages with little unique value. |
| **Inauthentic mentions** | Paid/spammy third-party mentions are suppressed by spam systems. | Flag any artificial link/mention schemes. |
| **Overfocusing on Schema** | Structured data is **not required** for AI display; no special AI schema exists. | Keep valid standard schema for rich results; flag bloated, inaccurate, or speculative schema work. |

### Empirical Rollout & Indexation Discipline (Practitioner Heuristics)

Keep a clear line between **Google's documented rules** above and **empirical practitioner observations** below. Cite these as operational risk-reduction heuristics, never as official Google ranking guarantees:

- **Fewer high-commercial-intent pages beat vanity volume**: Cut thin, speculative, or zero-intent pages before launching. A tight set of commercially relevant product/guide pages gives Google a cleaner site-wide quality signal than hundreds of diluted templates.
- **Avoid bulk-publishing & mass-indexing programmatic pages at once**: Practitioners repeatedly observe sharp Google visibility drops when even ~100+ programmatic or data-driven pages are published and crawled/indexed simultaneously (Bing tends to be much more permissive). Prefer staged, small-batch rollouts over mass launch-day indexing dumps. Exceptions exist, so frame this as risk management rather than a universal law.
- **Wave-based enforcement reality (pacing never rescues thin content)**: Google enforces core quality and spam policies in periodic update waves. Low-quality programmatic sites may see short-term traffic spikes and still get wiped when the next core/spam update window lands — regardless of whether pages were drip-fed. Content quality and controlled pacing work together; drip-feeding alone never protects thin pages.

---

## 3. Technical Structure & Crawlability

Generative AI visibility requires eligibility for Google Search indexing and snippets first.

### Repo & Live Checks
- **Initial HTML visibility (SSR/SSG vs. CSR)**:
  - Check whether primary content, headings, `<title>`, `<meta name="description">`, and links exist in the initial HTTP response (`raw=true` / `curl`), not only after client-side JS hydration.
  - Check for `<meta name="robots" content="noindex">` leaks on public pages or accidental indexing of internal search/admin pages.
- **`robots.txt`**:
  - Verify `/robots.txt` returns `200`, puts `Sitemap:` in a global or `User-agent: *` group (not trapped inside a single crawler block like `Baiduspider` only), does not accidentally block CSS/JS assets, and blocks private/admin/API routes (`/admin`, `/api/`).
  - Remember `robots.txt` groups do **not** inherit from `User-agent: *` — if named AI-bot groups (`GPTBot`, `ClaudeBot`, `Google-Extended`) exist, verify they still repeat `Disallow` rules for `/admin` and `/api/`.
- **`sitemap.xml`**:
  - Verify `/sitemap.xml` returns valid XML, includes canonical public URLs (and localized variants if multilingual), excludes `noindex` / `404` / redirect-only / form-confirmation / search-result / empty-category URLs, and uses real `<lastmod>` dates (not `new Date()` on every request).
  - Keep the sitemap focused on commercial and informational landing pages; omit low-intent legal/utility pages (e.g., `/privacy`, terms) even when they remain publicly reachable via footer links.
  - Sample every template type in the sitemap to confirm none return empty `200` shells, soft-404s, or WAF `403`/`430` responses.
- **Draft & empty-view containment**:
  - Verify unpublished/draft CMS records return real `404` on direct slug access (`published = 1` enforced in single-item lookups, not only in list/sitemap queries). Otherwise staged/drip-feed publishing leaks unfinished pages into the index.
  - Verify empty categories or zero-result filter pages are hidden from public navigation and emit `noindex,follow` (without `canonical`) or `404` if visited directly.
- **Canonical & `hreflang` hygiene**:
  - Every indexable page has a self-referencing `<link rel="canonical">` with full `https://` origin (and fail-fast production guards against `localhost` defaults).
  - Multilingual sites declare reciprocal `hreflang` links (`zh-CN`, `en`, `x-default`, etc.) and matching `<html lang="...">` + `og:locale`; avoid pointing `x-default` at a redirect chain when a direct root selector or default locale exists.
  - **Noindex hygiene**: Do not emit `rel="canonical"` or `hreflang` pointing to query-parameter URLs on `noindex` pages (such as internal search results).
  - **Filter/query parameter trap**: If `?category=...` or `?sort=...` changes `<h1>`, `<title>`, and `<meta name="description">`, verify `canonical` is consistent (either clean self-canonical + sitemap inclusion for meaningful landing filters, or `noindex`/canonical back to base for pure sort/pagination views — never send conflicting signals where `<title>` says Category A while canonical strips it). Also return real `404` (or `noindex`) for unknown filter values rather than `200` empty states.
- **Duplicate content & URL stability**:
  - Root `/` redirects cleanly or serves canonical content without duplicate `/index.html` / trailing-slash splits.
  - Custom 404 routes return actual HTTP `404` status (not soft-404 `200`).
- **Page experience & Image SEO**:
  - Meaningful `width`/`height` on `<img>` to prevent CLS, `fetchpriority="high"` on LCP hero/product image, `loading="lazy"` below the fold.
  - Descriptive `alt` text (not `"image1"` or empty on informative images).
  - Mobile responsiveness, readable contrast, and no intrusive interstitials.

---

## 4. Structured Data & Entity Details

Schema does not unlock AI features by itself, but accurate structured data strengthens rich results and disambiguates entities:

- **`Organization` / `LocalBusiness`**: Consistent legal name, `url`, actual `logo` image URL (avoid tiny SVG favicons if a proper brand image exists), localized `address`, and valid `contactPoint`.
- **`Product`**: Full canonical `@id` (not relative path), `name`, `description`, `image`, `brand`, and factual `additionalProperty` (never invent fake `AggregateRating` or `Offer` prices if none exist).
- **`Article` / `TechArticle` / `NewsArticle`**: Accurate `headline`, `datePublished`, `dateModified`, `inLanguage`, `author`/`publisher`, and `mainEntityOfPage`. Use `TechArticle`/`Article` rather than `NewsArticle` for evergreen technical guides.
- **`BreadcrumbList` & `FAQPage`**: Only mark up breadcrumbs and FAQs that are visibly rendered on the page.
- **Local & Ecommerce visibility**: For businesses selling products or operating physical locations, check whether Google Business Profile / Merchant Center readiness applies (accurate NAP: Name, Address, Phone, hours).

---

## 5. Agentic UX Readiness

Modern browser agents inspect screenshots, DOM structure, and the accessibility tree to compare options and complete tasks:

- **Semantic HTML**: Single `<h1>` per page, clean `<h2>`/`<h3>` hierarchy, `<main>`, `<nav>`, `<article>`, `<dl>`/`<table>` for specifications rather than nested generic `<div>` soup.
- **Comparable tables**: When offering multiple grades/plans/SKUs, provide a clean HTML `<table>` (`<thead>`, `<th scope="col">`, `<tbody>`) so users and agents can compare attributes side by side without clicking 15 tabs.
- **Accessible forms & task completion**: Explicit `<label for=...>`, helpful placeholders/hints, `aria-invalid`/`aria-describedby` errors, and direct pre-filled inquiry links (e.g. `/contact?product=X`) instead of dead-end generic contact links.

---

## 6. Measurement & Post-Audit Next Steps

Always close the loop on measurement where relevant:
- Verify the site in **Google Search Console** (and Bing Webmaster Tools where relevant) and submit a clean `sitemap.xml`.
- Monitor the **Generative AI performance report** in Search Console rather than third-party tools claiming "internal AI ranking scores".
- Inspect URL rendering via Search Console URL Inspection to confirm Googlebot sees the intended HTML and canonical.
- **Query-driven batch expansion**: Review real Search Console queries, impressions, and indexation coverage from the current batch before publishing the next batch of guides, categories, or data pages — expand toward proven user intent instead of bulk-generating pages speculatively.
