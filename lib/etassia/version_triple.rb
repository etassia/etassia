# frozen_string_literal: true

require "json"
require_relative "version"

module Etassia
  # The version triple a drawing is reproducible within (DIM SPEC §4):
  # the DIM document version, the layout engine version and algorithm, and
  # the renderer runtime version.
  module VersionTriple
    DIM_VERSION = "0.1"
    ELKR_NAME = "elkr"
    ELKR_VERSION = "0.2.0"
    ELKR_ALGORITHM = "layered"

    module_function

    def to_h(runtime: "ruby", renderer_version: Etassia::VERSION)
      flat(runtime, renderer_version).merge(
        "triple" => triple(runtime, renderer_version),
      )
    end

    def flat(runtime, renderer_version)
      {
        "document" => DIM_VERSION, "dim" => DIM_VERSION,
        "dim_version" => DIM_VERSION,
        "layout_engine" => ELKR_NAME, "layout_engine_name" => ELKR_NAME,
        "layout_engine_version" => ELKR_VERSION,
        "algorithm" => ELKR_ALGORITHM,
        "renderer" => "etassia", "renderer_name" => "etassia",
        "renderer_version" => renderer_version, "runtime" => runtime
      }
    end

    def triple(runtime, renderer_version)
      layout = { "name" => ELKR_NAME, "version" => ELKR_VERSION,
                 "algorithm" => ELKR_ALGORITHM }
      renderer = { "name" => "etassia", "version" => renderer_version,
                   "runtime" => runtime }
      { "document" => DIM_VERSION, "layout_engine" => layout,
        "renderer" => renderer }
    end

    def json(runtime: "ruby", renderer_version: Etassia::VERSION)
      JSON.generate(to_h(runtime: runtime, renderer_version: renderer_version))
    end
  end
end
