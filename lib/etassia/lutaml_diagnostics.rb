# frozen_string_literal: true

module Etassia
  # Keeps lutaml's diagnostics profile loadable under a non-UTF-8 locale.
  #
  # lutaml 0.12.60+ reads its diagnostics profile with File.read, which
  # validates the file's UTF-8 bytes against Encoding.default_external. In
  # a process whose locale is not UTF-8 (e.g. `ruby -EEUC-JP:UTF-8`, as the
  # CLI locale specs run) the lazy autoload of Lutaml::Model::Diagnostics
  # inside lutaml's transform logging raises
  # Encoding::InvalidByteSequenceError. Load it once while the external
  # encoding is UTF-8, then restore the caller's setting. Releases before
  # 0.12.60 have no diagnostics module.
  module LutamlDiagnostics
    module_function

    def preload
      require "lutaml/model"
      return unless Lutaml::Model.autoload?(:Diagnostics)

      previous_external = Encoding.default_external
      begin
        Encoding.default_external = Encoding::UTF_8
        require "lutaml/model/diagnostics"
      ensure
        Encoding.default_external = previous_external
      end
    end
  end
end

Etassia::LutamlDiagnostics.preload
