---
name: update-eol-patches
description: Update an EOL PHP version (5.6–8.1) to deb.sury.org's latest patch revision, the work a "Track deb.sury.org patches" issue asks for. Reviews the new patches into eol/patches/series.<X.Y>, bumps the Dockerfiles, builds every flavour and A/B tests the touched .phpt files against the published image.
argument-hint: "[X.Y]"
---

# Update deb.sury.org's patches for an EOL PHP version

PHP version: `$ARGUMENTS`. If it's empty, or there's no `eol/<X.Y>/` for it, ask the user which
version to update before doing anything else.

`eol/README.md` ("Updating deb.sury.org's patches") has the procedure and the curation rules; read
it first. This skill adds how to approach each step and the mistakes to avoid.

How to work:

- The user reviews every command. Run one step per Bash call and keep commands short. When a step
  needs more than a short pipeline (loops, parsing, comparisons), write it to a small script in
  the work directory, so it can be read once, rather than building a long one-liner.
- Use a work directory outside the repo (the session scratchpad if there is one), `$W` below.
  Downloads are untrusted data: give each its own empty directory.
- Docker and salsa.debian.org may need to run outside the sandbox.
- When something doesn't match what this skill describes (an issue format, a URL, a file layout,
  a naming convention), work out what changed and adapt, and tell the user. Ask when the change
  affects a decision.

## 1. Find the target

- Find the open issue the `Track deb.sury.org patches` workflow opened for the version (title like
  `PHP <X.Y> patches: new deb.sury.org build …`) with `gh issue list` and read it with
  `gh issue view`. It names the deb.sury.org revision (e.g. `7.3.33-42+debsuryorg13.1+1`), the
  Salsa commit whose `debian/patches` matches the build, and the patches added and removed.
- No issue: ask the user. They may want the commit found by hand, as the README describes (match
  the `debian/patches` tree id of the build's `*.debian.tar.xz`).
- The current commit is in `ARG DEB_PATCHES` and the current revision in `PHP_PATCHES` of
  `eol/<X.Y>/cli/Dockerfile`.
- Check the working tree is clean, run `git fetch origin`, then create `patches-<X.Y>-<N>` from
  `origin/main`, where `<N>` is the revision number (`42` above). The local `main` is often behind,
  and a stale one lacks recent fixes to the root Dockerfiles. If the branch exists, ask.

## 2. Get both patch sets

Download `debian/patches` at the current and at the new commit: the URL in `DEB_PATCHES` is a Salsa
archive filtered to that path, so use it as is and with the new commit.

- Salsa returns occasional 502s and truncated archives: retry, and check each download has a
  `series` and one file per patch it lists.
- Keep both sets: the old one tells what the version had, the new one is what gets reviewed.

## 3. Draft the series

Write `eol/patches/series.<X.Y>` over the new `series`.

- Match patches by name without the 4-digit number: deb.sury.org renumbers the series whenever it
  inserts or removes a patch, so numbers never match between revisions or versions.
- Some names repeat in one series (`fix-skipif-section.patch`, `NEWS.patch`); match them by name
  and occurrence, not just the first hit.
- Follow the new series' order exactly, one line per patch: the name to apply it, or
  `# <category>: <name>` to leave it out. `docker-php-source-patch` fails the build otherwise.
- Keep the header comment; add a category there if you introduce one.
- A patch keeps the decision its name has in this version's current series. A name the version
  didn't have takes the decision from the nearest version's series as precedent. Unmerged
  `patches-*` branches may hold newer decisions than `main`: check them (`git show
  <branch>:eol/patches/series.<V>`) and tell the user which ones you relied on.
- Review every patch the version didn't have, including those with a precedent: read its subject,
  message and diffstat, and the diff when they don't settle it. A precedent can be wrong for this
  version: check names that carry a version (`fix-…-for-7.3`) and patches touching code this
  version lacks.

Decide with the README's rules, extended by these:

- Apply security and bug-fix backports, with their tests, NEWS and follow-up fixes.
- Test-only patches are applied even when they target Debian's newer system libraries (gd, tzdata,
  ICU, OpenSSL 3, PCRE2…). Only those that need a left-out patch are `tests:`.
- A code patch built on a left-out patch is `build:`, and so is one that only matters with a
  system library our build doesn't use (e.g. `fix-for-pcre2-10.38` while the bundled PCRE2 is
  10.32; check the bundled version in the sources).
- `behaviour:` for changed defaults and new features, `packaging:` for Debian paths and packaging,
  `telemetry:` for deb.sury.org's DNS telemetry and anything extending it.

Then check the result:

- Every patch of the new series appears, in order, and nothing else does.
- No patch applied on `main` is left out now, unless deb.sury.org removed it from the series.
- Compare the patches that keep their name between the old and the new set (by name and
  occurrence, ignoring the `index` lines of the diffs). deb.sury.org sometimes extends a patch in
  place, with new code and tests under the same name, and the issue doesn't list it. Review the
  difference of an applied one like a new patch, and keep its added tests for step 8.
- Count the applied patches and the left-out ones per category, for the summaries.

## 4. Bump the Dockerfiles

In every `eol/<X.Y>/*/Dockerfile`, set the new full commit in `DEB_PATCHES`, and the revision
without epoch and build suffix (`deb.sury.org-7.3.33-42`) in `PHP_PATCHES` and the
`it.chialab.php.patches` label. Then grep for the old commit and revision: neither may remain.

## 5. Trial the patches on the sources

Before any build, apply the series to the PHP tarball, which is quick and finds most problems.

- Download `PHP_URL` from the cli Dockerfile and verify it against `PHP_SHA256`.
- Extract it fresh, and apply the applied patches in order with
  `patch -p1 --forward --no-backup-if-mismatch`, as `docker-php-source-patch` does.
- Stop at the first failure: later patches may depend on it. A failed patch leaves files
  half-applied, so every retry starts from a clean extraction.
- Note any fuzz; offsets are normal.
- Applying cleanly doesn't prove the series compiles: some patches depend on earlier ones (e.g.
  the bailout fix on `backport-ZSTR_MAX_LEN`). Only the build proves that.

A failure or fuzz is a reason to stop and ask the user.

## 6. Checkpoint: wait for the user

Before building, show the user the new patches and wait for their OK:

- **Applied**: grouped by what they fix (e.g. "mysqlnd GHSA-r6x9 partial fix and its tests",
  "FPM status crash fixes 0225–0230"), one line per group, naming the ones only this version has.
- **Left out**: every one, with its number, category and a short reason.
- **Decisions to review**: patches without precedent, precedents you overrode or took from an
  unmerged branch, and anything a reasonable reviewer could decide the other way, one line each
  with your recommendation.
- The counts from step 3 and the trial result.

## 7. Build

For each directory in `eol/<X.Y>/` (`cli` is tag `<X.Y>`, the others `<X.Y>-<flavor>`), run
`make build test VERSION=<tag>`, all in parallel in the background, each with its own log in `$W`.
Wait for them to finish instead of polling.

A compile error in a patched file usually means a patch depends on one that's left out: find it
and ask the user.

`make build` runs docker with `--quiet`, so a failure shows only the step that failed. The base
image (`chialab/php-base`) is built first: if it exists, the failure is in the extensions stage,
so rerun that stage with `docker image build --progress=plain --build-arg
BASE_IMAGE=chialab/php-base:<tag> -f Dockerfile -t chialab/php:<tag> .` (`Dockerfile.alpine` for
the Alpine flavours), which reuses the cache, and read the output before the `ERROR` line.

## 8. A/B test the touched tests

Run the `.phpt` files that the newly applied patches add or change (their `+++ b/…phpt` lines) on
the new build and on the published image, and compare. Only patches applied now and not on `main`
count, and so do the tests that a patch extended in place added (step 3).

Images:

- Use the local `chialab/php:<X.Y>` (cli) and `chialab/php:<X.Y>-fpm` builds. Pulling the
  published image under the same name overwrites the local tag, so first tag the local builds
  under other names, then pull and tag the published ones, then restore the local tags.
- Check `PHP_PATCHES` in each image to be sure which is which.

Sources:

- Take the tests from the new image's `/usr/src/php.tar.xz`, which has the patched tests, and run
  both images on them.
- Give each image its own copy of the sources. Two runs in the same directory overwrite each
  other's temporary files and fail with "Could not open input file", which looks like a real
  failure.

Running:

- `php run-tests.php -q -p /usr/local/bin/php <tests>` with `NO_INTERACTION=1`, with the copy
  mounted and as the working directory. `-p` is required.
- `sapi/fpm` tests run in the fpm image, as `www-data` (they refuse root), with
  `TEST_FPM_BINARY=/usr/local/sbin/php-fpm`. `www-data` must be able to write the source root and
  `sapi/fpm/tests`.
- The rest run in the cli image. One command per image and flavour.

Reading the results:

- Lines are separated by carriage returns. A result line is `<RESULT> <title> [<path>]`, sometimes
  with text after the bracket (`reason: …`); key results by the path.
- Check both sides ran the same number of tests and that it matches the list.
- Failed tests leave a `.diff` next to them in each copy.

Interpreting:

- PASS → FAIL is a regression: find the patch, show the diff, ask the user.
- FAIL on both: read the `.diff`. It's usually the environment: tzdata, FreeType metrics, the
  bundled libgd, the base image's OpenSSL policy. If the test can't reach the fix (e.g. 7.3's
  `gh16432` calls an `FPM\Tester` method 7.3 lacks), run a copy without the missing part on both
  images to check the fix itself.
- Network tests can be flaky (`ghsa-52jp-hrpf-2jff` with EPIPE): rerun a single failure before
  drawing conclusions.
- Apache and Alpine flavours are only built and checked with `make test`.

## 9. Final summary

Keep it short. If the verdict is **Not ready**, stop after the summary. If it is **Ready**, end
with the question for step 10.

Check `git status --short` first, then start with the verdict on its own line:

- **Ready to commit and push**, when every flavour built and passed `make test`, the A/B test has
  no PASS → FAIL, every test failing on both has a known cause, the diff holds only the
  Dockerfiles and `series.<X.Y>`, and no decision is waiting on the user.
- **Not ready**, followed by what blocks it, one line each, and what you recommend.

Then:

- One line: the version, the revision and the branch, and that every flavour built and passed
  `make test` (or which didn't).
- **Applied** and **left out** as at the checkpoint, noting any change since.
- **Tests**: the A/B counts per flavour (FAIL on new vs published), the FAIL → PASS count, every
  test failing on both with its cause in a few words, and any fix checked by hand.
- **Decisions to review**: only if there are any, one line each. Decisions the user accepted at
  the checkpoint don't block and aren't repeated, unless something since changed them.

Last, in a paragraph of its own, ask: "Commit, push `patches-<X.Y>-<N>` and open a PR that fixes
#<issue>?"

## 10. Checkpoint: commit, push and open the PR

Only after the user's go-ahead to that question; it is the request to commit, and it covers
nothing else.

- Stage only the `eol/<X.Y>/*/Dockerfile` files and `eol/patches/series.<X.Y>`, by path, and
  commit with the message `update patches for PHP <X.Y>`.
- Push with `git push -u origin patches-<X.Y>-<N>`.
- Open the PR against `main` with the title `update patches for PHP <X.Y>` and the body
  `fixes #<issue>`, so merging closes the issue. Add a line to the body only for something a
  reviewer can't see in the diff, such as a change outside the version's files.
- Give the user the PR link. Never merge it.
