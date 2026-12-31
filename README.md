<p align="center">
    <picture>
        <source media="(prefers-color-scheme: dark)" srcset="assets/scylla-lockup-outline-on-dark.svg">
        <source media="(prefers-color-scheme: light)" srcset="assets/scylla-lockup-outline-on-light.svg">
        <img alt="scylla" src="assets/scylla-lockup-outline-on-light.svg" width="640">
    </picture>
</p>

<p align="center">
    <em>A parser and formatter library written in Zig.</em>
</p>

<p align="center">
    <a href="build.zig.zon"><img alt="zig" src="https://img.shields.io/badge/zig-0.17.1%2B-blue.svg?style=flat-square"></a>
    <a href="LICENSE"><img alt="license" src="https://img.shields.io/badge/license-MIT-blue.svg?style=flat-square"></a>
</p>

<p align="center">
    <a href="examples/parse.zig"><strong>Example</strong></a>
    &middot;
    <a href="docs/django-templates.md"><strong>Django Templates</strong></a>
</p>

<br>

scylla parses and formats Zig, Rust, Go, Odin, Python, JavaScript, TypeScript, CSS, HTML and Django templates. A semantic layer resolves the scopes and references in a file. All memory is allocated at startup, before a file is parsed. The formatters are tested against reference tools such as ruff, rustfmt and gofmt.
