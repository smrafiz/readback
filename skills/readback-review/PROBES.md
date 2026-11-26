# readback-review probe lists

Paste only the lists readback-tier reported, in place of the brief's `Look especially for:` line, then append the domain hunt list.

Async probe list (only when a concurrency or shared-state trigger fired):
```
Look especially for (this diff adds async or shared-state code):
- Re-entrancy: can a callback, observer or event handler run while its owner is being updated or borrowed, or call back into that owner?
- Completion: is an async write, save or request treated as done (state updated, dialog closed, success shown) before it has actually completed, or when it failed?
- Cancellation: what happens if the task is dropped, the view closed, or the user acts again while work is pending?
- Ordering: can two in-flight operations finish out of order, so an older result overwrites a newer one?
- Stale captures: does a closure capture an index, handle or snapshot that may be stale when it runs?
```

Error-path probe list (only when readback-tier reported the error-path selector):
```
- Failure path: when each new call fails, throws or returns an error, what does the caller see? Is the failure swallowed, reported as success, or turned into a different exit code or status?
- Cleanup: can a trap, finally, defer or cleanup handler change the result or exit code of the code it wraps?
- Order: is a record (audit row, log, cache entry, flag) written before the action it records, or the action run before its guard? What if one succeeds and the other fails?
- Best-effort steps: does an optional step (reporting, metrics, a profile update) sit on the main path, so its failure breaks the main operation?
```

Wiring probe list (only when readback-tier reported the wiring selector):
```
- What else must change for this to work: routing or middleware matchers, allow-lists, security or database rules, build or deploy config, schema, generated types, registrations, exports?
- Names across boundaries: does every field, key, route, path or env name the new code uses exist, spelled exactly so, where it is defined?
- Read the files outside the diff that consume or gate this change, not only the diff.
```

Test-integrity probe list (only when readback-tier reported the test-integrity selector):
```
- Weakened tests: was an assertion deleted, loosened (exact value to "truthy", "contains", a wider range), skipped, or replaced by a mock of the code under test? Unless the request asked for it, that is MUST.
- Special-casing: does the source detect test input, or hard-code the expected values, instead of solving the general case?
- Wrong side: did the change make a test pass by changing behaviour other callers depend on?
```

The error-path, wiring and test-integrity lists are UNMEASURED: written from the bugs the 2026-11 pilot missed, not yet replayed on fresh cases.
