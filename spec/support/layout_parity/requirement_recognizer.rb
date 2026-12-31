# frozen_string_literal: true

module SpecSupport
  module LayoutParity
    # Logical requirement and element nodes shared by both SVG producers.
    class RequirementRecognizer
      ETASSIA_REQUIREMENT = /\Arequirement-(.+)\z/
      ETASSIA_ELEMENT = /\Aelement-(.+)\z/

      def container_kinds
        []
      end

      def elements(extractor, doc)
        doc.xpath("//g[@id]").filter_map do |group|
          kind, key = identify(extractor, group)
          next unless kind

          box = extractor.bbox(group)
          next unless box

          Element.new(kind: kind, key: key, bbox: box,
                      label: extractor.label(group))
        end
      end

      private

      def identify(extractor, group)
        id = stripped_id(group)
        requirement = id[ETASSIA_REQUIREMENT, 1]
        return [:requirement, requirement] if requirement

        element = id[ETASSIA_ELEMENT, 1]
        return [:element, element] if element
        return unless group["class"].to_s.split.include?("node")

        reference_kind(extractor.label(group), id)
      end

      def stripped_id(group)
        root_id = group.document.root["id"].to_s
        group["id"].delete_prefix("#{root_id}-")
      end

      def reference_kind(label, id)
        return [:requirement, id] if label.include?("<<Requirement>>")

        [:element, id] if label.include?("<<Element>>")
      end
    end
  end
end
