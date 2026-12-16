---
title: Components
layout: default
nav_order: 3
has_children: true
---

# Components

Every major part of the ALGT repository, with what it is, its key files, and how
to run it. Use the navigation on the left, or the summary below.

## Main modules

In `algt_tests/`, `library/`, `model_checker/` and `simulators/`.

| Component | Role | Language |
|---|---|---|
| [ALGT algorithm verification]({{ site.baseurl }}/components/algt-verification.html) | Formal proofs of geometric RT-planning routines | SWI-Prolog |
| [Model checker]({{ site.baseurl }}/components/model-checker.html) | Concurrent-interleaving verification | SWI-Prolog |
| [Language simulators]({{ site.baseurl }}/components/simulators.html) | Parsers + execution engines for Clarion, Pascal, LLVM, F# | Prolog / Logtalk / F# |
| [Shared library](https://github.com/dg1an3/ALGT/tree/main/library) | Vector, coordinate-system and DICOM predicates | SWI-Prolog |

## Samples

In `samples/`: source files used to test the simulators.

| Component | Role | Language |
|---|---|---|
| [Clarion projects]({{ site.baseurl }}/components/clarion-projects.html) | Real compiled DLL/EXE test cases for trace comparison | Clarion 11.1 + Python |
| [Pascal samples]({{ site.baseurl }}/components/pascal-samples.html) | Pascal/Lazarus corpus (modern + legacy) | Object Pascal |
| [F# projects]({{ site.baseurl }}/components/fsharp-projects.html) | F# verification and domain demos | F# |
| [Domain models]({{ site.baseurl }}/components/domain-models.html) | Clinical/imaging domain formalization | Logtalk |

## Experimental

In `experimental/`: not part of the core toolset.

| Component | Role | Language |
|---|---|---|
| [MCP servers]({{ site.baseurl }}/components/mcp-servers.html) | Model Context Protocol servers for tooling integration | Prolog / Erlang / Elixir / Python |
