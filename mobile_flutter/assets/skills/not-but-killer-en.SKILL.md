---
name: not-but-killer-en
description: >-
  Eliminates defensive "not...but..."-like rhetorical crutches from AI
  reasoning and prose while enforcing direct, evidence-backed academic writing.
  Use when drafting, revising, or polishing Chinese or English academic papers,
  abstracts, literature reviews, methods, results, discussions, conclusions,
  peer-review rebuttals, grant proposals, or technical analytical reports.
---

# not-but-killer-en

Eliminate defensive binary-pivot framing (`not X, but Y` / `不是……而是……`) from both reasoning chains and final prose. State conclusions directly with full academic rigor.

## 1. Purpose & Core Mandate

AI models frequently default to defensive strawman pivots—denying an imaginary misconception before stating the actual point (`not because X, but because Y`, `is not about X, but about Y`, `不是……而是……`). In academic prose, every word must carry propositional content. Fabricating an unasked foil wastes word budget, obscures the primary claim, and introduces false dichotomies.

- **Core rule**: Think and state findings directly. Present what the evidence shows, why it occurs, and within what scope it holds.
- **Cross-lingual scope**: Enforce every rule below equally whether the target manuscript is written in **Chinese** or **English**.

## 2. Cognitive Framing Protocol

Before drafting any sentence or paragraph, construct the underlying proposition in positive form:

`[Subject / Agent] + [Mechanism / Finding / Action] + [Evidence / Condition / Scope]`

- **Ban binary-pivot outlines**: Never plan a paragraph or argument as "first deny X, then assert Y."
- **Lead with the claim**: Place the primary finding, mechanism, or interpretation in the grammatical main clause.

## 3. Five Prohibited Pattern Families

Ban all five rhetorical families in both Chinese and English unless a sentence passes the Section 4 Whitelist:

| ID | Family | Chinese Triggers | English Triggers |
| :--- | :--- | :--- | :--- |
| **F1** | `direct_negation_pivot` | `不是X，而是Y`、`并非X，而是Y`、`并不是X，而是Y` | `is not X, but Y`, `not X; rather, Y`, `does not X; instead, it Y` |
| **F2** | `causal_deflection` | `不是因为X，而是因为Y`、`并非源于/由于X，而是源于/由于Y` | `not because X, but because Y`, `not due to X, but to Y`, `not driven by X, but by Y` |
| **F3** | `scope_essence_deflection` | `不在于X，而在于Y`、`问题不在于X，而在于Y`、`不是关于X，而是关于Y` | `is not about X, but about Y`, `is not a matter/question of X, but of Y`, `less about X and more about Y` |
| **F4** | `escalating_concession` | `不仅是X，更是Y`、`不仅仅是X，而且是Y`、`不单是X，更是Y` | `not only X, but (also) Y`, `not merely X, but Y`, `not just X, but Y` (when used as rhetorical padding) |
| **F5** | `defensive_framing` | `这并不意味着X，而是说明Y`、`不要将其视为X，而应理解为Y`、`与其说X，不如说Y` | `this does not mean/imply X; rather, it shows Y`, `rather than viewing X as A, we should see it as B` |

## 4. Legitimate-Contrast Whitelist

Negation or explicit contrast is permitted **only** when it supplies essential scientific information by satisfying at least one check below:

1. **Cited Falsification / Competing Hypothesis**: Explicitly refuting a named, cited prior study, mechanism, or null hypothesis ($H_0$). Name the source or hypothesis directly (`Contrary to Smith (2022), who attributed...`, `Smith 等 (2022) 认为……；本研究观测到……`) instead of using vague `not X, but Y` phrasing.
2. **Empirical Null or Boundary Result**: Reporting a measured non-significant effect (e.g., `p > 0.05`), experimental negative control, or explicit Methods exclusion criterion.
3. **Formal Conceptual Disambiguation**: Separating two formally defined constructs in the paper's taxonomy where conflation is a documented risk in the literature; state the target construct's operational definition positively first.

**Hard cap**: Allow zero purely rhetorical negation-pivots, and never stack consecutive negation-contrast sentences in the same paragraph even when scientifically justified.

## 5. Academic Rigor Guardrails

Direct prose must remain scholarly, precise, and properly hedged—never blunt, colloquial, or overclaimed:

- **Preserve epistemic calibration**: Keep appropriate academic modality (`indicates`, `suggests`, `under condition C`, `within the observed sample`; `表明`、`提示`、`在……条件下`、`在观测样本范围内`) without wrapping claims in defensive negations.
- **Maintain formal register**: Use discipline-standard terminology, active or appropriate passive voice, quantitative precision, and explicit boundary conditions.
- **Keep claims falsifiable**: Replace sweeping binary contrasts with exact parameter ranges, effect sizes, or theoretical scope.

## 6. Four Transformation Strategies

When a draft triggers F1–F5, rewrite using one of these four strategies:

- **S1. Delete the Strawman**: Remove the `not X` clause completely and assert `Y` directly.
- **S2. Mechanism-First Replacement**: Convert `not because A, but because B` into `B drives [outcome] via [mechanism]`.
- **S3. Explicit Quantitative / Entity Comparison**: When both A and B are real factors, report their measured magnitudes, weights, or distinct roles directly.
- **S4. Split Null Result & Positive Claim**: Report a verified negative finding in one clean clause or sentence and the positive finding in the next, avoiding theatrical pivots.

Consult [references/patterns-and-rewrites.md](./references/patterns-and-rewrites.md) for extended bilingual pattern variants, seven disciplinary before/after examples, and boundary calibration cases.

## 7. Execution & Self-Audit Workflow

Follow these steps on every drafting or editing task:

1. **Outline positively**: Write section/paragraph claims as direct propositions (`Subject + Mechanism/Finding + Scope`).
2. **Draft directly**: Enforce F1–F5 bans and Section 5 Academic Rigor Guardrails during generation.
3. **Run deterministic audit**:
   - Inspect every sentence manually against F1–F5.
   - When working with files on disk, run the bundled checker (`0` = clean, `1` = findings detected, `2` = error):
     ```bash
     python ./scripts/check_not_but.py --ui en <file>
     ```
4. **Rewrite & verify**: Transform every flagged match using S1–S4 (or verify it explicitly satisfies Whitelist Checks 1–3), then re-run the checker and verify logical flow, cohesion, and scholarly precision.

---

# Patterns, Rewrites, and Boundary Calibration

Reference bank for `not-but-killer`. Every rule and example applies symmetrically to Chinese and English academic manuscripts.

---

## 1. Extended Pattern Matrix (F1–F5)

### F1. Direct Negation-Pivot (`direct_negation_pivot`)
- **Chinese triggers**: `不是X，而是Y`、`并非X，而是Y`、`并不是X，而是Y`、`绝非X，而是Y`、`非但不是X，反而是Y`、`远非X，而是Y`、`与其说是X，倒不如说是Y`
- **English triggers**: `is not X, but Y`, `are not X, but Y`, `not X; rather, Y`, `not X, instead Y`, `does not X; instead, it Y`, `far from being X, it is Y`

### F2. Causal Deflection (`causal_deflection`)
- **Chinese triggers**: `不是因为X，而是因为Y`、`并非由于X，而是由于Y`、`并非源于X，而是源于Y`、`并非由X所致，而是由Y引起`、`与其归因于X，不如归因于Y`
- **English triggers**: `not because X, but because Y`, `not due to X, but to Y`, `not driven by X, but by Y`, `not caused by X, rather by Y`, `stems less from X than from Y`

### F3. Scope / Essence Deflection (`scope_essence_deflection`)
- **Chinese triggers**: `不在于X，而在于Y`、`问题不在于X，而在于Y`、`关键不在于X，而在于Y`、`重点不是X，而是Y`、`不是关于X，而是关于Y`、`本质上不是X，而是Y`
- **English triggers**: `is not about X, but about Y`, `is not a matter of X, but of Y`, `is not a question of X, but of Y`, `the issue is not X, but Y`, `less about X and more about Y`

### F4. Rhetorical Escalation Filler (`escalating_concession`)
- **Chinese triggers**: `不仅是X，更是Y`、`不仅仅是X，而且是Y`、`不单是X，更是Y`、`不光X，还Y`（用于修辞拔高或空泛赞美时）
- **English triggers**: `not only X, but (also) Y`, `not merely X, but Y`, `not just X, but Y`, `far more than X, it is Y` (when used for rhetorical inflation instead of enumerating two distinct empirical outcomes)

### F5. Pre-emptive Defensive Framing (`defensive_framing`)
- **Chinese triggers**: `这并不意味着X，而是说明Y`、`这并非否定X，而是强调Y`、`不要将其视为X，而应理解为Y`、`不应将X看作A，而应看作B`、`与其说X，不如说Y`
- **English triggers**: `this does not mean X; rather, it shows Y`, `this does not imply X, but rather Y`, `rather than viewing X as A, we should see it as B`, `instead of treating X as A, it is better understood as B`

---

## 2. Disciplinary Before/After Rewrite Bank

### Scenario 1 — Abstract (Engineering / Computer Science)
- **Bad (AI draft)**: "The latency reduction in our distributed scheduler is not because of aggressive caching, but because of lock-free queue partitioning, and it is not only faster, but also more resilient under burst traffic."
- **Diagnosis**: **F2 (`causal_deflection`) + F4 (`escalating_concession`)**. Wastes abstract word budget on an unmotivated caching strawman and uses theatrical escalation.
- **Good (Direct & rigorous)**: "Lock-free queue partitioning reduces tail latency in our distributed scheduler by 34% relative to baseline locking (`p < 0.001`), while preserving 99.4% throughput stability under simulated burst traffic."
- **Strategy**: **S2 (Mechanism-First Replacement) + S3 (Explicit Quantitative Comparison)**.

### Scenario 2 — Introduction / Research Gap (Social Sciences / Management)
- **Bad (AI draft)**: "Remote-work productivity loss is not about employee laziness, but about coordination friction across asynchronous workflows."
- **Diagnosis**: **F3 (`scope_essence_deflection`)**. Attacks a colloquial strawman ("laziness") unsuited to peer-reviewed management scholarship.
- **Good (Direct & rigorous)**: "Observed productivity variance in distributed teams aligns closely with coordination friction across asynchronous workflows, particularly delayed handoffs and fragmented task ownership (Lee et al., 2023)."
- **Strategy**: **S1 (Delete the Strawman)**.

### Scenario 3 — Literature Review (Humanities / Policy)
- **Bad (AI draft)**: "Early urban renewal statutes should not be viewed merely as housing interventions; rather, they functioned as fiscal instruments for municipal debt restructuring."
- **Diagnosis**: **F5 (`defensive_framing`) + F4 (`escalating_concession`)**. Uses hedging negation before asserting the historiographical thesis.
- **Good (Direct & rigorous)**: "Archival municipal budgets indicate that early urban renewal statutes operated concurrently as housing policy and fiscal instruments for municipal debt restructuring."
- **Strategy**: **S3 (Explicit Entity Comparison) + S1 (Delete the Strawman)**.

### Scenario 4 — Methodology / Scope (Experimental / Biomedical)
- **Bad (AI draft)**: "We excluded patients with prior hepatic impairment not because their baseline biomarkers were noisy, but because altered clearance rates confound drug half-life estimation."
- **Diagnosis**: **F2 (`causal_deflection`)**. Invents an irrelevant methodological excuse ("noisy biomarkers") before giving the real pharmacokinetic reason.
- **Good (Direct & rigorous)**: "We excluded patients with prior hepatic impairment because altered hepatic clearance confounds drug half-life estimation."
- **Strategy**: **S1 (Delete the Strawman)**.

### Scenario 5 — Results Interpretation (Empirical Quantitative)
- **Bad (AI draft)**: "The non-significant interaction term does not mean that income has no effect; rather, it indicates that the marginal effect stabilizes above the median bracket."
- **Diagnosis**: **F5 (`defensive_framing`)**. Delays the empirical finding with defensive boilerplate.
- **Good (Direct & rigorous)**: "The interaction term between income and treatment exposure did not reach statistical significance (`beta = 0.04`, `p = 0.41`). Subgroup estimates show that the marginal treatment effect stabilizes above the median income bracket (`95% CI [0.11, 0.28]`)."
- **Strategy**: **S4 (Split Null Result & Positive Claim)**.

### Scenario 6 — Discussion & Conclusion (Interdisciplinary)
- **Bad (AI draft)**: "Addressing algorithmic bias in clinical triage is not a matter of adjusting threshold cutoffs alone, but of auditing upstream diagnostic coding practices."
- **Diagnosis**: **F3 (`scope_essence_deflection`)**. Sets up a needless either/or pivot that obscures the operational relationship between the two steps.
- **Good (Direct & rigorous)**: "Mitigating algorithmic bias in clinical triage requires auditing upstream diagnostic coding practices alongside calibrating decision thresholds."
- **Strategy**: **S3 (Explicit Entity Comparison)**.

### Scenario 7 — Peer-Review Rebuttal Letter (Response to Reviewer)
- **Bad (AI draft)**: "The reviewer's concern about sample attrition is not because our retention protocol failed, but because follow-up overlapped with seasonal migration; this does not invalidate our estimates, rather it bounds their external validity."
- **Diagnosis**: **F2 (`causal_deflection`) + F5 (`defensive_framing`)**. Sounds evasive to reviewers instead of addressing attrition directly with sensitivity checks.
- **Good (Direct & rigorous)**: "We thank the reviewer for noting sample attrition. Follow-up coincided with seasonal labor migration, resulting in 14% attrition in Cohort B. Inverse-probability-weighted sensitivity analyses (Appendix Table S3) yield estimates consistent with the primary model (`delta = 0.02`), bounding external validity to non-migratory intervals."
- **Strategy**: **S2 (Mechanism-First) + S4 (Split Empirical Check & Scope)**.

---

## 3. Legitimate-Contrast Calibration Cases

Use these boundary cases to verify whether a negated or contrastive sentence passes the Section 4 Whitelist:

1. **PASS — Whitelist Check 1 (Cited Falsification)**:
   - *Example*: "Contrary to Chen et al. (2021), who modeled adsorption as a monolayer Langmuir process, our isotherm fits follow a multilayer Freundlich regime (`R^2 = 0.992` vs. `0.841`)."
   - *Why it passes*: Explicitly names a cited competing model (`Chen et al., 2021`) and reports quantitative model-fit evidence without vague strawman phrasing.
2. **PASS — Whitelist Check 2 (Empirical Null Result)**:
   - *Example*: "Temperature variations between 20 °C and 35 °C produced no detectable shift in catalytic selectivity (`p = 0.68`). Selectivity increased by 18% when co-catalyst loading rose from 1 wt% to 3 wt%."
   - *Why it passes*: Reports a measured null control followed by a separate positive finding using **S4** cleanly.
3. **PASS — Whitelist Check 3 (Formal Conceptual Disambiguation)**:
   - *Example*: "Here, *epistemic uncertainty* denotes reducible variance arising from sparse training coverage; *aleatoric uncertainty* refers to irreducible observation noise inherent to the sensor."
   - *Why it passes*: Defines both formal constructs directly and positively without `not X, but Y` rhetoric.
4. **FAIL — Borderline Rhetorical Disguise (Rewrite Required)**:
   - *Draft*: "Our contribution lies less in proposing a new loss function and more in unifying three training schedules."
   - *Why it fails*: Uses disguised **F3** (`less in X and more in Y`) to deprecate part of the work before stating the contribution.
   - *Rewrite*: "Our primary contribution is a unified framework integrating three previously separate training schedules."
