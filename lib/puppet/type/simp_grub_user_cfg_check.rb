# frozen_string_literal: true

Puppet::Type.newtype(:simp_grub_user_cfg_check) do
  @doc = <<~EOM
    @summary Warn when GRUB's `user.cfg` sets a password that Puppet overrides

    `grub2-setpassword` and the OS installer store the password of the GRUB
    `root` user in `user.cfg`. A `grub_user` resource for `root` takes
    precedence over that file, so the password in it does not work at the GRUB
    prompt. This type logs a warning on every run, including `--noop` runs,
    while that is the case.

    It never changes the system and never reports a change. `simp_grub` declares
    it; it is not meant to be used directly.

    @api private
  EOM

  newparam(:name) do
    desc 'The GRUB user managed by Puppet. Only `root` can be set in `user.cfg`, so other users are not checked.'
    isnamevar
  end

  newparam(:password) do
    desc 'The password that Puppet manages for the user, in plain text or PBKDF2 form. No warning is logged if `user.cfg` sets the same password.'
  end

  validate do
    raise(Puppet::Error, '`password` is a required parameter') unless self[:password]
  end

  # Called once per run, whether or not the run is noop
  def retrieve
    warn_if_overridden
    super
  end

  # @return [String] the `user.cfg` that GRUB loads on this system
  def user_cfg_path
    link = File.directory?('/sys/firmware/efi') ? '/etc/grub2-efi.cfg' : '/etc/grub2.cfg'
    # Read the link instead of resolving it, since its target may not exist
    grub_cfg = File.symlink?(link) ? File.expand_path(File.readlink(link), '/etc') : '/boot/grub2/grub.cfg'

    File.join(File.dirname(grub_cfg), 'user.cfg')
  end

  # @return [String, nil] the password hash set in `user.cfg`, if any
  def user_cfg_password(path)
    return unless File.file?(path)

    value = File.read(path).scan(%r{^\s*GRUB2_PASSWORD=(.*)$}).flatten.last
    value = value.to_s.strip.delete(%q('"))
    value unless value.empty?
  rescue SystemCallError => e
    debug("Could not read #{path}: #{e.message}")
    nil
  end

  # @return [Boolean] whether the managed password is known to match `hash`
  #
  # Two different hashes of the same password can't be recognized as equal.
  def same_password?(hash)
    managed = self[:password]
    return managed.casecmp?(hash) if managed.start_with?('grub.pbkdf2.')

    match = hash.match(%r{\Agrub\.pbkdf2\.sha512\.([1-9]\d*)\.((?:\h\h)+)\.((?:\h\h)+)\z})
    return false unless match

    require 'openssl'

    rounds, salt, digest = match.captures
    OpenSSL::PKCS5.pbkdf2_hmac(
      managed, [salt].pack('H*'), rounds.to_i, digest.length / 2, OpenSSL::Digest.new('SHA512')
    ).unpack1('H*').casecmp?(digest)
  end

  def warn_if_overridden
    return unless self[:name] == 'root'

    path = user_cfg_path
    hash = user_cfg_password(path)
    return if hash.nil? || same_password?(hash)

    warning(
      "The GRUB password for 'root' in #{path} (set by grub2-setpassword or the OS installer) is not in effect: " \
      'simp_grub::password overrides it. To change the GRUB password, set simp_grub::password. ' \
      "To stop this warning, remove the GRUB2_PASSWORD line from #{path} or set simp_grub::password to its value.",
    )
  end
end
