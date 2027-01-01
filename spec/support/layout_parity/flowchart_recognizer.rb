# frozen_string_literal: true

module SpecSupport
  module LayoutParity
    # Flowchart elements for both sides (contract section 1):
    #   reference: g.node id="flowchart-<id>-<n>", g.cluster id="<id>"
    #   Etassia:    g id="node-<id>",               g id="cluster-<id>"
    # The label group (reference g.label, g.cluster-label) is excluded from a
    # bbox: mermaid draws an attribute-less placeholder rect in it.
    class FlowchartRecognizer
      LABEL_CLASSES = %w[label cluster-label].freeze
      REFERENCE_NODE = /\Aflowchart-(.+)-\d+\z/
      ETASSIA_NODE = /\Anode-(.+)\z/
      ETASSIA_CLUSTER = /\Acluster-(.+)\z/

      def container_kinds
        [:cluster]
      end

      def elements(extractor, doc)
        entries = element_entries(extractor, doc)
        plain = plain_keys(entries)
        entries.filter_map do |group, element|
          next if newline_artifact?(group) && plain[[element.kind, element.key]]

          element
        end
      end

      private

      def element_entries(extractor, doc)
        doc.xpath("//g[@id or @data-id]").filter_map do |group|
          element = element(extractor, group)
          [group, element] if element
        end
      end

      def plain_keys(entries)
        entries.reject { |group, _| newline_artifact?(group) }
          .to_h { |_, element| [[element.kind, element.key], true] }
      end

      def newline_artifact?(group)
        group["id"].to_s.include?("\\n")
      end

      def element(extractor, group)
        kind, key = identify(group)
        return unless kind

        box = extractor.bbox(group, exclude: LABEL_CLASSES)
        return unless box

        label = extractor.label(group)
        key = cluster_key(key, label) if kind == :cluster
        Element.new(kind: kind, key: key.to_s.gsub("\\n", "").strip,
                    bbox: box, label: label)
      end

      def cluster_key(key, label)
        normalized = label.to_s.gsub(/\s+/, " ").strip
        normalized.empty? ? key : normalized
      end

      def identify(group)
        id = group["id"] || group["data-id"]
        classes = group["class"].to_s.split
        reference_kind(reference_id(group), classes) || etassia_kind(id)
      end

      def reference_id(group)
        return group["data-id"].to_s unless group["id"]

        root_id = group.document.root["id"].to_s
        group["id"].delete_prefix("#{root_id}-")
      end

      def reference_kind(id, classes)
        return [:node, id[REFERENCE_NODE, 1] || id] if classes.include?("node")

        [:cluster, id] if classes.include?("cluster")
      end

      def etassia_kind(id)
        if (key = id[ETASSIA_NODE, 1])
          [:node, key]
        elsif (key = id[ETASSIA_CLUSTER, 1])
          [:cluster, key]
        end
      end
    end
  end
end
