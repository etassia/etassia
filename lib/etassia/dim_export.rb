# frozen_string_literal: true

# rubocop:disable Layout/LineLength, Metrics

module Etassia
  # Exports a parsed text-notation diagram as a canonical DIM 0.2 document.
  # Flowchart models (Mermaid flowchart and the DOT translator) and
  # PlantUML/Mermaid IR graphs map onto DIM nodes, edges and labels.
  module DimExport
    module_function

    def from_source(source, path: nil, notation: nil)
      resolved = Notation.resolve(explicit: notation, path: path, source: source)
      parsed = resolved.parse(source)
      from_parsed(parsed, notation_id: resolved.id)
    end

    def from_parsed(parsed, notation_id:)
      diagram = parsed.diagram
      graph = graph_for(diagram)
      document = Dim::Document.new(dim: Dim::VERSION,
                                   notation: dim_notation(notation_id, parsed.type),
                                   graph: graph)
      document.validate!
      document.to_json
    end

    def graph_for(diagram)
      if diagram.is_a?(Diagram::Flowchart)
        flowchart_graph(diagram)
      elsif diagram.is_a?(IR::Graph)
        ir_graph(diagram)
      else
        raise Engine::PipelineError,
              "DIM export is not supported for #{diagram.class} diagrams"
      end
    end

    def flowchart_graph(diagram)
      children = diagram.nodes.map do |node|
        Dim::Node.new(id: node.id, content: blocks(node.id, node.label))
      end
      edges = diagram.edges.each_with_index.map do |edge, index|
        edge_model("edge-#{index + 1}", edge.source_id, edge.target_id, edge.label)
      end
      Dim::Graph.new(id: "root", children: children, edges: edges)
    end

    def ir_graph(graph)
      nodes = graph.nodes.select { |node| visible_ir_node?(node) }
      ids = nodes.map(&:id)
      children = nodes.map do |node|
        Dim::Node.new(id: node.id, content: blocks(node.id, node.label))
      end
      edges = graph.edges.select do |edge|
        ids.include?(edge.source_id) && ids.include?(edge.target_id)
      end.each_with_index.map do |edge, index|
        edge_model(edge.id || "edge-#{index + 1}", edge.source_id,
                   edge.target_id, edge.label)
      end
      Dim::Graph.new(id: "root", children: children, edges: edges)
    end

    def visible_ir_node?(node)
      node.parent_id.nil? && !node.label.to_s.empty?
    end

    def blocks(id, label)
      text = label.to_s
      text = id.to_s if text.empty?
      return [] if text.empty?

      [Dim::ContentBlock.new(kind: "label", text: text, role: "title")]
    end

    def edge_model(id, source, target, label)
      attrs = { id: id.to_s, sources: [source.to_s], targets: [target.to_s] }
      text = label.to_s
      attrs[:label] = Dim::EdgeLabel.new(text: text) unless text.empty?
      Dim::Edge.new(**attrs)
    end

    def dim_notation(notation_id, type)
      prefix = notation_id == :plantuml ? "plantuml" : "mermaid"
      "#{prefix}-#{type.to_s.tr('_', '-')}"
    end
  end
end
# rubocop:enable Layout/LineLength, Metrics
