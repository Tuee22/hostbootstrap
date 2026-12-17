# Demo Documentation Standard

**Status**: Authoritative source
**Supersedes**: N/A
**Referenced by**: [documents index](README.md), [demo quality](engineering/demo_quality.md), [demo README](../README.md)
**Policy release**: 0.1.0.0

> **Purpose**: Define how the demo's documents are written and checked, by adopting the common documentation
> release and stating what the demo adds to it.

The demo carries its own documentation suite because it is a consumer that must stand on its own. The common
checker validates the suite from the demo's root, with no demo binary, no service and no build. This standard
adopts the common release, so a rule this page does not restate still applies, and the demo relaxes none.

## Adoption

The demo adopts policy release `0.1.0.0`. The overlay `quality/profile.yaml` names that release, and the
[development plan standard](../DEVELOPMENT_PLAN/development_plan_standards.md) names the same one, so a single
release judges the documents and the plan. The overlay is additive: it declares the three document categories
below, the source the demo governs and the eight governed topics, and it enables one local rule.

## Metadata Block

Every page under `documents/` opens with a `# Title` line. The block that follows carries `**Status**`,
`**Supersedes**` and `**Referenced by**` in that order, and then a `> **Purpose**:` blockquote of one sentence.
The status is `Authoritative source`, `Supporting reference` or `Draft`. The two standards add a
`**Policy release**` line to the block. No YAML front matter is used, so a header reads as prose and diffs as
text.

## Taxonomy

The documents are grouped in three categories, and a directory outside them is refused:

| Category | Holds |
|---|---|
| `architecture` | what the demo contains and how its parts relate |
| `engineering` | the contracts its sources, package and suite are held to |
| `operations` | what an operator runs and what each command leaves behind |

File names are lowercase snake_case with a `.md` suffix, and `README.md` is the only exception. A page in
`architecture` carries a `## TL;DR` or `## Executive Summary` section, because a reader meets the summary first.

## The Local Validation Rule

The one rule the overlay adds is `local.require-validation-section`. A page under `documents/architecture/`
carries a level-two `## Validation` section with a nonempty body. The architecture contract is the one whose
claims are observations, so the page says which observation proves each claim. The rule is additive, which is why
the demo's suite checks the overlay still enables it: the common release accepts a profile that stops requiring
the section.

## Links

Every relative link resolves, with the exact case of its target, and a link that names a heading finds it. A
page links only to another governed file. The demo's sources, chart and images are named in code spans and never
linked, and no link leaves the demo root. The checker cannot compare the case of a path that leaves the root, so
it judges such a link by existence alone, and a link that happens to resolve inside the checkout stops resolving
the moment the demo stands alone. The suite holds this with a relocated copy of the governed tree.

A page never cites a phase or a sprint by number. It names the owner by title, and the numbering lives only in
[the development plan](../DEVELOPMENT_PLAN/README.md).

## Checking

The standalone checker takes the demo's root and prints that the documentation gate passed, or one line for each
finding, naming the rule, the file and the defect. Run it from the outer checkout's `quality/` directory, which holds
the foundation's quality workspace and is `../quality` from the demo's directory:

```text
cd ../quality && cabal run hostbootstrap-quality -- docs --root <absolute path of the demo>
```

The same verdict is held by the demo suite's `demo governance` group, which also breaks one input at a time and
asserts the exact finding. [The quality contract](engineering/demo_quality.md) states how those controls are built.
