# Pinned by digest; the tag is documentation (Docker resolves by digest).
# Moving it: https://keystone.knight-owl.dev/engine/runtime-image/#images
#
# We assemble the image from its inputs rather than inherit one: Ubuntu from
# Canonical, which rebuilds it on its own schedule; Pandoc from the static binary
# each release publishes, in the `pandoc` stage; and TeX Live from a pinned
# snapshot, in the `base` stage. Each moves on its own cadence, and the image
# carries only what the engine uses.
ARG BASE_IMAGE=ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd

# TL_SNAPSHOT pins TeX Live to a frozen daily tlnet snapshot. Moving it:
# https://keystone.knight-owl.dev/engine/runtime-image/#tex-live
#
# Held here for two reasons:
#   - Later snapshots have fancyvrb 5.0. With it, a note in a box, an aside say,
#     loses its link when any note holds code. The fix is fancyvrb's to make:
#     https://github.com/latex3/hyperref/issues/452
#   - Snapshots after 2026/12/18 keep package licenses in a file of their own,
#     where the generator of the image's notices doesn't look yet.
ARG TL_SNAPSHOT=2026/12/01

# pandoc-lint, the release binary publish.sh lints with. Moving its pins:
# https://keystone.knight-owl.dev/engine/runtime-image/#pandoc-and-pandoc-lint
#
# provenance: build
# renovate: datasource=github-release-attachments depName=knight-owl-dev/prettier-plugin-pandoc
ARG PANDOC_LINT_AMD64=v0.7.0@sha256:aff98b3519a4500d202173bdf9b80b93cf5b8188ae5380ea24d3bbefe03b7db2
# provenance: build
# renovate: datasource=github-release-attachments depName=knight-owl-dev/prettier-plugin-pandoc
ARG PANDOC_LINT_ARM64=v0.7.0@sha256:44627589ad4b472806a5d47dab09e1abd5760d284ac3e6e348993135822c94ad

# Pandoc's release. Moving its pins:
# https://keystone.knight-owl.dev/engine/runtime-image/#pandoc-and-pandoc-lint
#
# renovate: datasource=github-release-attachments depName=jgm/pandoc
ARG PANDOC_AMD64=3.15@sha256:b1b952cf00581713d9141f571b1855bc40fc766061ea97e51bba6f48efa0ddac
# renovate: datasource=github-release-attachments depName=jgm/pandoc
ARG PANDOC_ARM64=3.15@sha256:715e5137b7594c243c4f5462ebae6d62d9d3f5bfa826f4ae833ade5e40a07052

# --- yq ---
# Throwaway stage: only the yq binary reaches the final image.
FROM mikefarah/yq:4.55.1@sha256:fa87b3ad7c976c0bed64906caf15d7038da29b47d70259a613aa7694de6dc71b AS yq

# --- assembled TeX Live base (builder) ---
# The Ubuntu base carries no TeX Live, so we install our own: install-tl fetches
# scheme-infraonly from the pinned snapshot, then tlmgr adds the general
# pandoc/XeLaTeX package closure the engine needs. This stage is a BUILDER:
# nothing it installs is carried into the runtime image. The final stage COPYs
# the finished /opt/texlive tree into a fresh base instead. Docker
# layers are additive, so a build tool installed here could not be reclaimed by
# purging downstream. The COPY-into-clean-stage drops it.
#
# base-fonts installs first: the closure below pulls its packages in as
# dependencies whether or not they are named, and tlmgr adds nothing to a
# package already present.
#
# It holds only format-agnostic, non-Keystone packages; Keystone's own packages
# layer on in the keystone-tex stage. The fonts and keystone-tex stages derive
# FROM it, inheriting the TeX Live install and its pinned tlmgr repository.
FROM ${BASE_IMAGE} AS base
ARG TL_SNAPSHOT
COPY .docker/packages/keystone.aptconf /etc/apt/apt.conf
# Not removed with install-tl below: the fonts and keystone-tex stages build
# FROM here and install from this tree.
COPY .docker/packages /tmp/packages
RUN /tmp/packages/apt-install.sh \
      --from-file /tmp/packages/apt/bootstrap.build.packages \
      --from-file /tmp/packages/apt/fonts.runtime.packages
ENV PATH="/opt/texlive/texdir/bin/default:${PATH}"
COPY .docker/texlive/install-texlive.sh /tmp/install-texlive.sh
COPY .docker/texlive/texlive-pubkey.asc /tmp/texlive-pubkey.asc
RUN /tmp/install-texlive.sh && rm /tmp/install-texlive.sh /tmp/texlive-pubkey.asc && \
    /tmp/packages/tlmgr-install.sh --with-doc \
      --from-file /tmp/packages/tlmgr/base-fonts.packages && \
    /tmp/packages/tlmgr-install.sh \
      --from-file /tmp/packages/tlmgr/base.packages \
      --from-file /tmp/packages/tlmgr/babel.packages \
      --from-file /tmp/packages/tlmgr/hyphen.packages && \
    fmtutil-sys --all && \
    chmod -R o+w /opt/texlive/texdir/texmf-var

# --- pandoc (throwaway stage) ---
# From `base` for the wget it already carries; only the binary reaches the
# stages that run it.
FROM base AS pandoc
ARG TARGETARCH
ARG PANDOC_AMD64
ARG PANDOC_ARM64
COPY .docker/releases /tmp/releases
RUN /tmp/releases/install-pandoc.sh "${TARGETARCH}" \
      "${PANDOC_AMD64}" "${PANDOC_ARM64}" /staging

# --- font extractor (throwaway stage) ---
# Installs the font packages from the pinned snapshot, then stages the files the
# registry references (via extract-fonts.sh + fonts/list-builtin.lua) and each
# family's license beside them, refusing a license the registry names and the
# copy list never staged. Only that staged tree reaches the final image:
# Docker layers are additive, so the packages and their docs could not be
# reclaimed downstream, and discarding this stage is what drops them.
#
FROM base AS fonts
RUN /tmp/packages/tlmgr-install.sh --with-doc \
      --from-file /tmp/packages/tlmgr/fonts.packages
# The extractor reads the file list from the registry, so it needs the filters
# tree (fonts/registry.lua + loader + its ks_require deps) and a Lua to run it:
# pandoc lua.
COPY --from=pandoc /staging/pandoc /usr/local/bin/pandoc
COPY .pandoc/filters /tmp/filters
COPY .docker/fonts /tmp/fonts
COPY .docker/fonts/vendored /opt/texlive/texdir/texmf-dist
RUN /tmp/fonts/extract-fonts.sh pandoc lua /tmp/filters/lib/fonts/list-builtin.lua && \
    /tmp/fonts/extract-font-licenses.sh /tmp/fonts/licenses.copy.txt \
      pandoc lua /tmp/filters/lib/fonts/list-builtin-licenses.lua

# --- pandoc-lint (throwaway stage) ---
# From `base` for the wget it already carries; only the unpacked release
# reaches the final image.
FROM base AS pandoc-lint
ARG TARGETARCH
ARG PANDOC_LINT_AMD64
ARG PANDOC_LINT_ARM64
COPY .docker/releases /tmp/releases
RUN /tmp/releases/install-pandoc-lint.sh "${TARGETARCH}" \
      "${PANDOC_LINT_AMD64}" "${PANDOC_LINT_ARM64}" /staging

# --- Keystone TeX Live layer (builder) ---
# Keystone's own packages atop the general `base`. Still a builder: the final
# runtime stage COPYs this stage's finished /opt/texlive tree.
FROM base AS keystone-tex
RUN /tmp/packages/tlmgr-install.sh --from-file /tmp/packages/tlmgr/keystone-tex.packages
# Drop build-time cruft the XeLaTeX runtime never reads (package docs and .dtx
# sources), then refresh the file database so the copied tree's ls-R matches.
# Reclaimed for real: the final stage COPYs this tree AFTER the removal.
RUN rm -rf /opt/texlive/texdir/texmf-dist/doc \
           /opt/texlive/texdir/texmf-dist/source \
           /opt/texlive/texdir/tlpkg/backups && \
    mktexlsr

# --- runtime image ---
# A fresh base, so nothing the builder stages installed is carried in. Pandoc,
# the assembled TeX Live tree and the slim fonts arrive by COPY; the apt layer
# below is the only one this image installs for itself.
FROM ${BASE_IMAGE}
COPY .docker/packages/keystone.aptconf /etc/apt/apt.conf
COPY .docker/packages /tmp/packages
RUN /tmp/packages/apt-install.sh \
      --from-file /tmp/packages/apt/fonts.runtime.packages \
      --from-file /tmp/packages/apt/engine.runtime.packages \
      --from-file /tmp/packages/apt/init.runtime.packages && \
    rm -rf /tmp/packages
# The rm leaves the running container with no build input in its filesystem.
# Layers being additive, it reclaims nothing; the base stage above says why.
ENV PATH="/opt/texlive/texdir/bin/default:${PATH}"

# The assembled TeX Live tree (general base + Keystone packages), build tools
# left behind. Binaries, formats, and ls-R travel with it under /opt/texlive.
COPY --from=keystone-tex /opt/texlive /opt/texlive

COPY --from=yq /usr/bin/yq /usr/local/bin/yq

# GPL-2.0-or-later: the binary travels with its license, its notices, and
# SOURCE, which names the tree it was built from.
COPY --from=pandoc-lint /staging/pandoc-lint /usr/local/bin/pandoc-lint
COPY --from=pandoc-lint /staging/LICENSE /staging/NOTICE.md /staging/SOURCE \
  /usr/share/doc/pandoc-lint/

# The registry-referenced font files and their licenses, staged slim by the
# `fonts` stage. Nothing here has a tlmgr database entry and nothing needs one:
# fonts/registry.lua resolves each built-in font by explicit path under this root
# (its FONTS_ROOT).
COPY --from=fonts /staging/ /opt/keystone/fonts/

# After the large layers above, so a Pandoc bump leaves them cached.
COPY --from=pandoc /staging/pandoc /usr/local/bin/pandoc

# Pandoc's user data directory, on the read-only path Pandoc's own images use:
# under HOME it would be writable, and every run without --data-dir reads it.
ENV XDG_DATA_HOME=/usr/local/share

# IDs are pinned: the UID stamps ownership on bind-mounted build output, and an
# implicitly assigned next-free UID shifts when the base image gains an account.
RUN groupadd --gid 1001 publisher && \
    useradd --no-log-init --create-home --shell /usr/sbin/nologin \
      --uid 1001 --gid 1001 publisher

WORKDIR /keystone

# .hooks/ is where a hook leaves its socket, and the engine only reads it.
# Docker seeds an empty volume from the mountpoint of whichever container
# mounts it first, so the directory ships in the image for its mode: a volume
# Docker had to create itself arrives root-owned, and a hook running as any
# other user could not bind there. A hook image does the same for its side,
# since either may be first. Sticky and world-writable for the reason /tmp is:
# any hook may add its own socket, none may remove another's.
#
# .hooks-cache/ is where the engine remembers what a hook answered. It ships
# here for its mode under the same seeding rule, world-writable because compose
# runs the engine as the invoking user and the image cannot know that UID. Not
# sticky: only the engine's own service mounts this one, so there is no second
# writer whose files need protecting.

# The image mirrors a template's layout: NOTICE.md links into .licenses/, so the
# same relative path has to resolve here and in a project's tree.
COPY .licenses/ /usr/share/doc/keystone/.licenses/
COPY NOTICE.md /usr/share/doc/keystone/
COPY .pandoc/ .pandoc/
# The system shortcuts are checked here, once per image; see .docker/shortcuts/.
COPY .docker/shortcuts /tmp/shortcuts
RUN /tmp/shortcuts/compile-system-shortcuts.sh && rm -rf /tmp/shortcuts
RUN chmod +x .pandoc/publish.sh .pandoc/import.sh .pandoc/export-sample.sh && \
    chown -R publisher:publisher /keystone && \
    mkdir -p .hooks && chmod 1777 .hooks && \
    mkdir -p .hooks-cache && chmod 0777 .hooks-cache

# --- OCI metadata (last to avoid busting layer cache on version bumps) ---
ARG BASE_IMAGE
ARG KEYSTONE_VERSION=local
LABEL maintainer="Knight Owl <support@knight-owl.dev>"
LABEL org.opencontainers.image.licenses="GPL-2.0-or-later"
LABEL org.opencontainers.image.authors="Knight Owl LLC"
LABEL org.opencontainers.image.source="https://github.com/knight-owl-dev/keystone"
LABEL org.opencontainers.image.base.name="${BASE_IMAGE}"
LABEL org.opencontainers.image.version="${KEYSTONE_VERSION}"
LABEL org.opencontainers.image.description="Keystone publishing image: Ubuntu and Pandoc's static binary"
# --- end OCI metadata ---

# Engine version, readable at runtime. The OCI label above carries the same
# value, but labels are invisible from inside the container. `local` on an
# unversioned build.
ENV KEYSTONE_VERSION=${KEYSTONE_VERSION}

# publisher
USER 1001:1001

# tini is PID 1, where a command gets no default signal handling. It passes a
# stop or Ctrl-C to the command's whole process group (-g), so the program in
# the foreground ends with the script running it, and reaps what the build
# leaves behind. -s keeps it reaping when a second init runs ahead of it.
# Replacing this entrypoint drops tini, so a call replacing it passes `--init`
# and `-e TINI_KILL_PROCESS_GROUP=1`, Docker's tini with the same -g.
ENTRYPOINT ["/usr/bin/tini", "-s", "-g", "--", "/bin/bash"]
