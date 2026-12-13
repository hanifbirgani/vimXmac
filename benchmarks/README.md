# Hint lookup microbenchmark

From the project directory, run:

```bash
swiftc -O Sources/HintCore/HintCore.swift benchmarks/main.swift -o /tmp/vimXmac-bench
/tmp/vimXmac-bench
```

To compare with 0.1.0, substitute its `Sources/HintCore/HintCore.swift` path and use the same workload and machine. Five timed runs, median; the generated code set and input template are constructed before timing. The checksum verifies equal selection results. This does not measure native application startup, Accessibility traversal, or overlay rendering.
