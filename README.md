[![License](https://img.shields.io/:license-apache-blue.svg)](https://www.apache.org/licenses/LICENSE-2.0.html)
[![CII Best Practices](https://bestpractices.coreinfrastructure.org/projects/73/badge)](https://bestpractices.coreinfrastructure.org/projects/73)
[![Puppet Forge](https://img.shields.io/puppetforge/v/simp/simp_grub.svg)](https://forge.puppetlabs.com/simp/simp_grub)
[![Puppet Forge Downloads](https://img.shields.io/puppetforge/dt/simp/simp_grub.svg)](https://forge.puppetlabs.com/simp/simp_grub)
[![Build Status](https://travis-ci.org/simp/pupmod-simp-simp_grub.svg)](https://travis-ci.org/simp/pupmod-simp-simp_grub)

#### Table of Contents

<!-- vim-markdown-toc GFM -->

* [Overview](#overview)
* [This is a SIMP module](#this-is-a-simp-module)
* [Module Description](#module-description)
* [Setup](#setup)
  * [What simp_grub affects](#what-simp_grub-affects)
* [Usage](#usage)
  * [GRUB2](#grub2)
* [Limitations](#limitations)
* [Development](#development)
  * [Unit tests](#unit-tests)
  * [Acceptance tests](#acceptance-tests)

<!-- vim-markdown-toc -->

## Overview

## This is a SIMP module

This module is a component of the [System Integrity Management Platform](https://simp-project.com)

If you find any issues, please submit them via [JIRA](https://simp-project.atlassian.net/).

Please read our [Contribution Guide] (https://simp.readthedocs.io/en/stable/contributors_guide/index.html).

## Module Description

Provides a Hiera-friendly interface to GRUB 2 configuration activities.

Currently supports setting administrative GRUB 2 passwords.

See [REFERENCE.md](REFERENCE.md) for more details.

See [puppet/augeasproviders_grub](https://forge.puppet.com/modules/puppet/augeasproviders_grub)
for additional information on GRUB management.

## Setup

### What simp_grub affects

`simp_grub` helps manage the GRUB configuration on your systems.

## Usage

Simply ``include simp_grub`` and set the ``simp_grub::password`` parameter to
password protect GRUB.

### GRUB2

You must set the administrative username.

Example: Set the admin username:

```yaml
---
simp_grub::admin: my_admin_username
```

Passwords that are not in PBKDF2 format will be encrypted for you.

#### `grub2-setpassword` and the installer's GRUB password

`grub2-setpassword` and the OS installer store a password for the GRUB `root`
user in `user.cfg`, usually `/boot/grub2/user.cfg`. The users managed by
`simp_grub` are loaded after that file, so on a host that applies `simp_grub`:

* If `simp_grub::admin` is `root`, `simp_grub::password` replaces the password in
  `user.cfg`. Each Puppet run logs a warning while `user.cfg` sets a different
  password. The file itself is never changed. Before `simp_grub::password` is
  first applied, such as on a `--noop` run, the warning says that the password
  will be overridden.
* If `simp_grub::admin` is another user, that user replaces `root` as the GRUB
  superuser, so the password in `user.cfg` can't be used to edit boot entries.
  No warning is logged in this case.

To change the GRUB password, set `simp_grub::password` instead of running
`grub2-setpassword`. To keep the password in `user.cfg`, which also stops the
warning, set `simp_grub::password` to the `grub.pbkdf2.sha512...` value of its
`GRUB2_PASSWORD` line.

**Do not remove the `GRUB2_PASSWORD` line from `user.cfg`.** GRUB may stop asking
for a password without it; see [Limitations](#limitations).

If `simp_grub::password` is a PBKDF2 hash, it is compared with `user.cfg` as
text, so a different hash of the same password also logs the warning.

## Limitations

SIMP Puppet modules are generally intended to be used on a Red Hat Enterprise
Linux-compatible distributions.

See [metadata.json](./metadata.json) for the full list of supported operating
systems.

The `grub_user` provider in `augeasproviders_grub` has two problems when
`simp_grub::admin` is `root`:

* When it first applies the password, it doesn't write the `set superusers` line
  that makes GRUB ask for one. GRUB then asks for a password only if `user.cfg`
  has a `GRUB2_PASSWORD` line. Without one, anyone at the console can edit boot
  entries. Check that `/etc/grub.d/02_puppet_managed_users` has a
  `set superusers` line. If it doesn't, changing `simp_grub::password` once adds
  it. Setting `simp_grub::admin` to a user other than `root` avoids the problem.
* With `simp_grub::purge_unmanaged_users: true`, it can purge its own `root`
  entry on every run. `simp_grub::password` then never takes effect, and the
  warning about `user.cfg` keeps saying that its password will be overridden.

## Development

Please read our [Contribution Guide] (https://simp.readthedocs.io/en/stable/contributors_guide/index.html).

### Unit tests

Unit tests, written in ``rspec-puppet`` can be run by calling:

```shell
bundle exec rake spec
```

### Acceptance tests

To run the system tests, you need [Vagrant](https://www.vagrantup.com/) installed. Then, run:

```shell
bundle exec rake beaker:suites
```

Some environment variables may be useful:

```shell
BEAKER_debug=true
BEAKER_provision=no
BEAKER_destroy=no
BEAKER_use_fixtures_dir_for_modules=yes
```

* `BEAKER_debug`: show the commands being run on the STU and their output.
* `BEAKER_destroy=no`: prevent the machine destruction after the tests finish so you can inspect the state.
* `BEAKER_provision=no`: prevent the machine from being recreated. This can save a lot of time while you're writing the tests.
* `BEAKER_use_fixtures_dir_for_modules=yes`: cause all module dependencies to be loaded from the `spec/fixtures/modules` directory, based on the contents of `.fixtures.yml`.  The contents of this directory are usually populated by `bundle exec rake spec_prep`.  This can be used to run acceptance tests to run on isolated networks.
