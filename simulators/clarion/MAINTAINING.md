# Maintaining the clarion_sim pack

Notes for maintainers of `unified/`, which is published as the SWI-Prolog pack
`clarion_sim`. This file is kept outside that directory so that it does not ship in
the pack archive. Files inside it ship unless `unified/.gitattributes` leaves them out.

## Releasing a version

Set the version in `unified/pack.pl`, merge to main, and push the tag
`clarion_sim-<version>` on main. `.github/workflows/release-pack.yml` tests it and attaches
the archive to a GitHub release; the run's summary has the `pack_publish/2` commands that
then register it with SWI-Prolog. A registered version cannot be replaced, so a fix needs
a new version number.

## Authorship of earlier commits

Some of the code in `unified/` was committed under the GitHub account `DLaneAtElekta`, in
part with the email address `derek.lane@elekta.com`. That is a personal account
created by Derek G Lane and later associated with the Elekta organization on
GitHub. Derek states that this was personal-time work on a personal computer,
where git's email setting had inadvertently been set to a work address. The
commit history is left as it was recorded.
