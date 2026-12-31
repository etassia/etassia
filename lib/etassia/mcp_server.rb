# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics, Style/RescueModifier

require "json"
require "digest"

module Etassia
  # Minimal stdio MCP server exposing Etassia render/detect/version/hash/diff
  # tools. JSON-RPC 2.0 messages are newline-delimited on stdin/stdout.
  module McpServer
    TOOLS = [
      { name: "render", description: "Render a diagram source to SVG text",
        inputSchema: { type: "object", properties: { source: { type: "string" } },
                       required: ["source"] } },
      { name: "detect", description: "Detect the diagram type of a source",
        inputSchema: { type: "object", properties: { source: { type: "string" } },
                       required: ["source"] } },
      { name: "version", description: "Return the engine version triple",
        inputSchema: { type: "object", properties: {} } },
      { name: "hash", description: "Return the SHA-256 of a diagram source or SVG",
        inputSchema: { type: "object", properties: { text: { type: "string" } },
                       required: ["text"] } },
      { name: "diff", description: "Render source and compare against expected SVG bytes",
        inputSchema: { type: "object", properties: { source: { type: "string" },
                                                     expected: { type: "string" } }, required: %w[source expected] } },
    ].freeze

    module_function

    def handle(request)
      id = request["id"]
      case request["method"]
      when "initialize"
        result = { "protocolVersion" => "2025-06-18",
                   "capabilities" => { "tools" => {} },
                   "serverInfo" => { "name" => "etassia", "version" => Etassia::VERSION } }
        response(id, result)
      when "tools/list"
        response(id, "tools" => TOOLS)
      when "tools/call"
        tools_call(id, request.fetch("params", {}))
      when "notifications/initialized", "notifications/cancelled"
        nil
      else
        error(id, -32_601, "Method not found: #{request['method']}")
      end
    end

    def tools_call(id, params)
      name = params["name"]
      args = params["arguments"] || {}
      text = invoke(name, args)
      response(id, "content" => [{ "type" => "text", "text" => text }])
    rescue StandardError => e
      error(id, -32_000, "#{e.class}: #{e.message}")
    end

    def invoke(name, args)
      case name
      when "render" then Etassia.render(args.fetch("source"))
      when "detect" then Etassia::Notation.resolve(explicit: nil, path: nil, source: args.fetch("source")).id.to_s
      when "version" then Etassia::Runtime.version_triple
      when "hash" then Digest::SHA256.hexdigest(args.fetch("text"))
      when "diff"
        rendered = Etassia.render(args.fetch("source"))
        JSON.generate("equal" => rendered == args.fetch("expected"),
                      "rendered_sha256" => Digest::SHA256.hexdigest(rendered))
      else raise ArgumentError, "Unknown tool: #{name}"
      end
    end

    def response(id, result)
      { "jsonrpc" => "2.0", "id" => id, "result" => result }
    end

    def error(id, code, message)
      { "jsonrpc" => "2.0", "id" => id, "error" => { "code" => code, "message" => message } }
    end

    def serve(input = $stdin, output = $stdout)
      input.each_line do |line|
        next if line.strip.empty?

        request = JSON.parse(line)
        reply = handle(request)
        next unless reply

        output.puts(JSON.generate(reply))
        output.flush
      end
    end
  end
end
# rubocop:enable Layout/LineLength, Metrics, Style/RescueModifier
