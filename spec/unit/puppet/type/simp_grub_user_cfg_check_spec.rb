# frozen_string_literal: true

require 'spec_helper'
require 'openssl'
require 'tmpdir'

describe Puppet::Type.type(:simp_grub_user_cfg_check) do
  def pbkdf2(password, salt = 'salt')
    digest = OpenSSL::PKCS5.pbkdf2_hmac(password, salt, 1000, 64, OpenSSL::Digest.new('SHA512'))
    "grub.pbkdf2.sha512.1000.#{salt.unpack1('H*').upcase}.#{digest.unpack1('H*').upcase}"
  end

  let(:name) { 'root' }
  let(:password) { 'managed' }
  let(:resource) { described_class.new(name: name, password: password) }

  it 'requires a password' do
    expect { described_class.new(name: 'root') }.to raise_error(Puppet::Error, %r{`password` is a required parameter})
  end

  describe 'the warning' do
    let(:tmpdir) { Dir.mktmpdir }
    let(:user_cfg) { File.join(tmpdir, 'user.cfg') }
    let(:content) { "GRUB2_PASSWORD=#{pbkdf2('other')}\n" }
    let(:logs) { [] }
    # The stock 01_users entry, then the one that grub_user adds
    let(:stock_entry) { "    password_pbkdf2 root ${GRUB2_PASSWORD}\n" }
    let(:grub_cfg) { "#{stock_entry}password_pbkdf2 root #{pbkdf2('managed')}\n" }
    let(:warnings) { logs.select { |log| log.level == :warning }.map(&:message) }

    before :each do
      Puppet[:statedir] = tmpdir
      Puppet[:statefile] = File.join(tmpdir, 'state.yaml')
      Puppet[:transactionstorefile] = File.join(tmpdir, 'transactionstore.yaml')
      Puppet::Util::Log.newdestination(Puppet::Test::LogCollector.new(logs))
      File.binwrite(user_cfg, content) if content
      File.write(File.join(tmpdir, 'grub.cfg'), grub_cfg) if grub_cfg
      allow(resource).to receive(:user_cfg_path).and_return(user_cfg)
    end

    after :each do
      FileUtils.remove_entry(tmpdir)
    end

    def apply(noop: false)
      catalog = Puppet::Resource::Catalog.new
      resource[:noop] = noop
      catalog.add_resource(resource)
      catalog.apply
    end

    shared_examples 'a warning' do
      it 'is logged once, without the hash, a change or an edit' do
        transaction = apply
        expect(warnings).to contain_exactly(a_string_matching(%r{'root' in #{Regexp.escape(user_cfg)} .*is not in effect}))
        expect(warnings.first).not_to include('grub.pbkdf2')
        expect(warnings.first).to include('Do not remove that line')
        expect(warnings.first).not_to match(%r{(?<!not )remove}i)
        expect(transaction.changed?).to be_empty
        expect(File.read(user_cfg)).to eq(content)
      end
    end

    shared_examples 'no warning' do
      it 'is logged' do
        apply
        expect(logs.select { |log| [:warning, :err].include?(log.level) }).to be_empty
      end
    end

    context 'when user.cfg has a different password' do
      it_behaves_like 'a warning'

      it 'is logged in noop mode' do
        apply(noop: true)
        expect(warnings).to contain_exactly(a_string_including('is not in effect'))
      end
    end

    shared_examples 'a warning about a pending override' do
      [true, false].each do |noop|
        it "does not call the password ineffective or suggest removing it (noop: #{noop})" do
          apply(noop: noop)
          expect(warnings).to contain_exactly(a_string_including('will be overridden once Puppet applies simp_grub::password'))
          expect(warnings.first).not_to match(%r{not in effect|remove})
        end
      end
    end

    context 'when grub.cfg only has the stock root entry' do
      let(:grub_cfg) { stock_entry }

      it_behaves_like 'a warning about a pending override'
    end

    context 'when grub.cfg only has another managed user' do
      let(:grub_cfg) { "#{stock_entry}password_pbkdf2 admin #{pbkdf2('managed')}\n" }

      it_behaves_like 'a warning about a pending override'
    end

    context 'when grub.cfg does not exist' do
      let(:grub_cfg) { nil }

      it_behaves_like 'a warning about a pending override'
    end

    context 'when user.cfg has invalid UTF-8' do
      let(:content) { "# \xFF\nGRUB2_PASSWORD=#{pbkdf2('other')}\n" }

      it_behaves_like 'a warning'
    end

    [2_000_000_000, 2_147_483_648].each do |rounds|
      context "when user.cfg has a hash with #{rounds} rounds" do
        let(:content) { "GRUB2_PASSWORD=#{pbkdf2('managed').sub('.1000.', ".#{rounds}.")}\n" }

        before(:each) { expect(OpenSSL::PKCS5).not_to receive(:pbkdf2_hmac).with('managed', anything, rounds, any_args) }

        it_behaves_like 'a warning'
      end
    end

    context 'when user.cfg has a different hash than the managed one' do
      let(:password) { pbkdf2('managed') }

      it_behaves_like 'a warning'
    end

    context 'when user.cfg has an unrecognized value' do
      let(:content) { "GRUB2_PASSWORD=garbage\n" }

      it_behaves_like 'a warning'
    end

    context 'when user.cfg has a hash of the managed password' do
      let(:content) { "GRUB2_PASSWORD=#{pbkdf2('managed')}\n" }

      it_behaves_like 'no warning'
    end

    context 'when user.cfg has the managed hash' do
      let(:password) { pbkdf2('other') }

      it_behaves_like 'no warning'
    end

    context 'when the managed user is not root' do
      let(:name) { 'admin' }

      it_behaves_like 'no warning'
    end

    context 'when user.cfg does not exist' do
      let(:content) { nil }

      it_behaves_like 'no warning'
    end

    context 'when user.cfg has no password' do
      let(:content) { "# GRUB2_PASSWORD=old\nGRUB2_PASSWORD=\n" }

      it_behaves_like 'no warning'
    end
  end

  describe '#user_cfg_path' do
    before :each do
      allow(File).to receive(:directory?).and_call_original
      allow(File).to receive(:directory?).with('/sys/firmware/efi').and_return(efi)
      allow(File).to receive(:symlink?).and_call_original
      allow(File).to receive(:readlink).and_call_original
      links.each do |link, target|
        allow(File).to receive(:symlink?).with(link).and_return(!target.nil?)
        allow(File).to receive(:readlink).with(link).and_return(target)
      end
    end

    let(:links) do
      { '/etc/grub2.cfg' => '../boot/grub2/grub.cfg', '/etc/grub2-efi.cfg' => '../boot/efi/EFI/redhat/grub.cfg' }
    end

    context 'with BIOS' do
      let(:efi) { false }

      it { expect(resource.user_cfg_path).to eq('/boot/grub2/user.cfg') }
    end

    context 'with UEFI and grub.cfg on the EFI system partition (EL8)' do
      let(:efi) { true }

      it { expect(resource.user_cfg_path).to eq('/boot/efi/EFI/redhat/user.cfg') }
    end

    context 'with UEFI and grub.cfg in /boot/grub2 (EL9 and later)' do
      let(:efi) { true }
      let(:links) { { '/etc/grub2-efi.cfg' => '../boot/grub2/grub.cfg' } }

      it { expect(resource.user_cfg_path).to eq('/boot/grub2/user.cfg') }
    end

    context 'without the /etc symlink' do
      let(:efi) { true }
      let(:links) { { '/etc/grub2-efi.cfg' => nil } }

      it { expect(resource.user_cfg_path).to eq('/boot/grub2/user.cfg') }
    end
  end
end
