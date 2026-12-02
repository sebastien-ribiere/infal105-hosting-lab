# Dérive le verrou CANDIDAT du verrou de la baseline précédente. Entrée : guildops.lock.json de main.
# Variables : ia ma ca ib mb cb (digests d'index, de manifeste linux/amd64 et de config des révisions a et b).
.previous_baseline = {
  tag: .tag, commit: .commit, package_lock_blob: .package_lock_blob,
  approved_registry: .application.approved_registry,
  revisions: (.application.revisions | map_values({index_digest, manifest_digest_linux_amd64, config_digest}))
}
| .commit = "4ea018b9ca4d6e552dca2dcfd8d27120244c7bb1"
| .tag = null
| .candidate_of = "rebaseline-da-v2"
| .source_status = "pinned_candidate_sha"
| .oci_status = "candidate_built_in_isolated_registry_not_distributed"
| .application.pending_approved_registry = .application.approved_registry
| .application.approved_registry = null
| .application.lab_registry_repository = "127.0.0.1:5105/infal105/guildops-mmo-candidat"
| .application.revisions.a |= (.index_digest = $ia | .manifest_digest_linux_amd64 = $ma | .config_digest = $ca)
| .application.revisions.b |= (.index_digest = $ib | .manifest_digest_linux_amd64 = $mb | .config_digest = $cb)
| .application.registry_status = "CANDIDAT : construit le 2026-12-02 dans un registre de labo isolé (127.0.0.1:5105 du moteur de qualification), NON diffusé. approved_registry est volontairement null tant que le formateur n a pas décidé la diffusion ; pending_approved_registry porte la cible. Ne pas fusionner ce verrou avant la promotion (qualification/rebaseline/PROMOTION.md)."
| .qualification = { report: "qualification/rebaseline/RAPPORT.md", date: "2026-12-02", revision_tested_by_recipe: "a", status: "candidate_in_progress" }
