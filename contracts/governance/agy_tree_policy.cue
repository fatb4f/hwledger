// hwledger-specific tree hygiene policy exported for `agy-admin guard seed --policy`.
// Matches agy-admin-golang contracts/basic_workflow/git_worktree/fragment.cue:#TreePolicy
// while permitting github.com/fatb4f/hwledger roots and blocking private bench/inventory paths.
package governance

#TreePolicy: close({
	allowedRoots:          [...string & !=""] & [_, ...]
	forbiddenPrefixes:     [...string & !=""]
	forbiddenFileNames:    [...string & !=""]
	forbiddenFilePrefixes: [...string & !=""]
	requireCleanWorktree:  bool
	requireTrackedOnly:    bool
})

hwledgerTreePolicy: #TreePolicy & {
	allowedRoots: [
		"AGENTS.md",
		"README.md",
		"contracts",
		"cue.mod",
		"py",
		"pyproject.toml",
		"schema",
		"scripts",
		"semconv",
		"tests",
		"uv.lock",
		".agents",
		".github",
		".gitignore",
	]
	forbiddenPrefixes: [
		".agents/plugins.json",
		".passage/",
		".ssh/",
		"secrets/",
		".env/",
		"bin/",
		"build/",
		"inventory/",
		"state/",
		"semconv/dist/",
	]
	forbiddenFileNames: [
		".env",
		"id_rsa",
		"id_ed25519",
		".netrc",
	]
	forbiddenFilePrefixes: [
		".env.",
	]
	requireCleanWorktree: true
	requireTrackedOnly:   true
}
