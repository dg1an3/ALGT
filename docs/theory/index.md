---
title: Theory
layout: default
nav_order: 5
has_children: true
permalink: /theory/
---

# Theory

Why ALGT represents legacy programs as logic, what the simulator's rules mean,
and what it takes to say that two systems behave the same.

| Document | Question it answers |
|---|---|
| [Programming with Occam's Razor]({{ site.baseurl }}/theory/occams-razor.html) | Why predicate logic? It states what legacy code means in a form small enough to reason about. **Start here.** |
| [Semantics of the Clarion Simulator]({{ site.baseurl }}/theory/clarion-semantics.html) | What does the simulator do? Its behavior as structural operational semantics, with the rules matched to the Prolog code. |
| [Compositional Semantics]({{ site.baseurl }}/design-docs/compositional-semantics.html) | When can one component replace another? Bisimilarity as the release criterion. This one is part of the [design documents]({{ site.baseurl }}/design-docs/). |
