# CandyAI licensing and Community Edition gate

## Current finding

The source-derived CandyAI tree is not wholly MIT-licensed. The root `LICENSE` expressly excludes the `enterprise/` directory and directs readers to `enterprise/LICENSE`. That Enterprise license restricts production use and redistribution absent the applicable Chatwoot subscription or other agreement.

The current hardening-branch source tree was inspected at commit `4d6a65ee38940730525040c600ed4021d5d95295` using its recursive Git tree:

- 10,817 tracked paths in the repository tree.
- 711 paths under `enterprise/` (523 files and 188 directories).
- 362 paths under `spec/enterprise/`.
- The tracked Enterprise source includes application code, controllers, models, jobs, views, configuration, libraries, and assets.
- Root `LICENSE` and `NOTICE.md` both preserve the upstream licensing distinction.

These counts are a source-tree inventory, not a legal classification of every individual file. The Enterprise directory is removed from the Community Edition build context by the release workflow and from the CE test/security-scan jobs. The current CE workflow verifies the two excluded directories are absent before building. The CE test workflow has passed on the current hardening head, including the full backend test matrix, frontend tests, lint, and security scan.

## Release workflow and remaining limitations

The Community Edition publishing workflow is `.github/workflows/publish_foss_docker.yml`. It:

1. Requires the repository variable `CANDYAI_RELEASE_APPROVED=true` before building.
2. Removes `enterprise/` and `spec/enterprise/`.
3. sets the `CW_EDITION="ce"` marker and verifies the excluded directories are absent.
4. Builds and publishes the CE image only after the approval job succeeds.

The release gate is intentionally fail-closed. Do not set `CANDYAI_RELEASE_APPROVED=true` until the outstanding review is complete.

The following work is still required:

- **Dependency licenses:** audit the complete Ruby `Gemfile.lock` dependency graph and JavaScript `pnpm-lock.yaml` graph, including transitive dependencies, bundled/vendor assets, fonts, icons, and generated artifacts. The repository currently has no verified complete SBOM/license manifest in this review.
- **CE runtime verification:** prove the stripped release tree boots and operates without any Enterprise-only constant, initializer, asset, route, task, or runtime dependency. Passing CE specs is useful evidence but is not a substitute for an image-level runtime smoke test.
- **Release artifact inspection:** inspect the actual built image and its included source/assets/notices; the current workflow's directory-presence check does not independently prove the complete image is free of restricted code or assets.
- **Legal/release-owner review:** review the exact release tree, dependency notices, and distribution model. This engineering inventory is not legal advice or a legal determination that every remaining file may be distributed under MIT.

## Release rule

CandyAI's product requirement is no recurring Chatwoot Cloud or Enterprise software subscription. Therefore:

1. Build on Community Edition capabilities and CandyAI-owned additions only.
2. Do not depend on Enterprise-only code or services.
3. Preserve upstream MIT notices and all applicable third-party license notices.
4. Keep the release approval variable unset until the dependency, artifact, runtime, and legal/release-owner reviews are complete.
5. Do not describe the current full source tree as wholly MIT-licensed.

## Upstream references

- [Chatwoot repository license](https://github.com/chatwoot/chatwoot/blob/develop/LICENSE)
- [Chatwoot Enterprise license](https://github.com/chatwoot/chatwoot/blob/develop/enterprise/LICENSE)
- [Chatwoot self-hosted plans](https://www.chatwoot.com/pricing/self-hosted-plans)
