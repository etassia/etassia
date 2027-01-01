# Coverage matrix

Every diagram type of both families against its reference-corpus
status (issue #430). DERIVED by `rake notations:coverage` — never
hand-edited; the source of truth is the live notations plus the
scoreboards.

## Mermaid (24 carried)

| Type | Keyword | Corpus | Scoreable | Passing | Status |
|---|---|---|---|---|---|
| flowchart | graph, flowchart, or flowchart-elk | 331 | 275 | 275 | 275/275 scoreable passing; 56 damaged or rejected |
| sequence | sequenceDiagram | 126 | 122 | 122 | 122/122 scoreable passing; 4 damaged or rejected |
| class_diagram | classDiagram | 465 | 327 | 321 | 321/327 scoreable passing; 138 damaged or rejected |
| state_diagram | stateDiagram or stateDiagram-v2 | 234 | 219 | 219 | 219/219 scoreable passing; 15 damaged or rejected |
| er_diagram | erDiagram | 160 | 148 | 148 | 148/148 scoreable passing; 12 damaged or rejected |
| user_journey | journey | 35 | 27 | 27 | 27/27 scoreable passing; 8 damaged or rejected |
| gantt | gantt | 26 | 23 | 23 | 23/23 scoreable passing; 3 damaged or rejected |
| pie | pie | 49 | 40 | 40 | 40/40 scoreable passing; 9 damaged or rejected |
| timeline | timeline | 17 | 16 | 16 | 16/16 scoreable passing; 1 damaged or rejected |
| quadrant | quadrantChart | 10 | 9 | 9 | 9/9 scoreable passing; 1 damaged or rejected |
| git_graph | gitGraph | 168 | 144 | 144 | 144/144 scoreable passing; 24 damaged or rejected |
| mindmap | mindmap | 55 | 45 | 45 | 45/45 scoreable passing; 10 damaged or rejected |
| kanban | kanban | 41 | 39 | 39 | 39/39 scoreable passing; 2 damaged or rejected |
| radar | radar-beta | 42 | 23 | 22 | 22/23 scoreable passing; 19 damaged or rejected |
| block | block-beta | 13 | 6 | 6 | 6/6 scoreable passing; 7 damaged or rejected |
| requirement | requirementDiagram | 25 | 25 | 25 | 25/25 scoreable passing |
| xychart | xychart-beta | 2 | 1 | 1 | 1/1 scoreable passing; 1 damaged or rejected |
| architecture | architecture-beta | 32 | 19 | 19 | 19/19 scoreable passing; 13 damaged or rejected |
| sankey | sankey-beta | 1 | 0 | 0 | all 1 cases damaged or rejected |
| packet | packet-beta | 4 | 4 | 4 | 4/4 scoreable passing |
| treemap | treemap or treemap-beta | 10 | 9 | 9 | 9/9 scoreable passing; 1 damaged or rejected |
| c4 | C4Context, C4Container, C4Component, C4Dynamic, C4Deployment, or a C4 diagram | 47 | 31 | 25 | 25/31 scoreable passing; 16 damaged or rejected |
| info | info | 14 | 11 | 11 | 11/11 scoreable passing; 3 damaged or rejected |
| error | error | 4 | 0 | 0 | all 4 cases damaged or rejected |

## PlantUML

| Type | Corpus | Oracle-valid | Passing | Status |
|---|---|---|---|---|
| class_diagram | 39 | 39 | 39 | 39/39 oracle-valid cases pass; 0/39 cases are rejected by the pinned oracle |
| sequence_diagram | 95 | 95 | 95 | 95/95 oracle-valid cases pass; 0/95 cases are rejected by the pinned oracle |
| activity_diagram | 37 | 37 | 37 | 37/37 oracle-valid cases pass; 0/37 cases are rejected by the pinned oracle |
| usecase_diagram | 2 | 2 | 2 | 2/2 oracle-valid cases pass; 0/2 cases are rejected by the pinned oracle |
| component_diagram | 16 | 16 | 16 | 16/16 oracle-valid cases pass; 0/16 cases are rejected by the pinned oracle |
| state_diagram | 42 | 42 | 42 | 42/42 oracle-valid cases pass; 0/42 cases are rejected by the pinned oracle |
| entity_diagram | 2 | 2 | 2 | 2/2 oracle-valid cases pass; 0/2 cases are rejected by the pinned oracle |
| network_diagram | 2 | 2 | 2 | 2/2 oracle-valid cases pass; 0/2 cases are rejected by the pinned oracle |
| timing_diagram | 3 | 3 | 3 | 3/3 oracle-valid cases pass; 0/3 cases are rejected by the pinned oracle |
| ebnf_diagram | 2 | 2 | 2 | 2/2 oracle-valid cases pass; 0/2 cases are rejected by the pinned oracle |
| mindmap | 4 | 4 | 4 | 4/4 oracle-valid cases pass; 0/4 cases are rejected by the pinned oracle |
| gantt | 17 | 16 | 16 | 16/16 oracle-valid cases pass; 1/17 cases are rejected by the pinned oracle |
| object_diagram | 2 | 2 | 2 | 2/2 oracle-valid cases pass; 0/2 cases are rejected by the pinned oracle |
| git_diagram | 10 | 10 | 10 | 10/10 oracle-valid cases pass; 0/10 cases are rejected by the pinned oracle |
| ditaa_diagram | 15 | 15 | 15 | 15/15 oracle-valid cases pass; 0/15 cases are rejected by the pinned oracle |

## Reference gaps (not carried)

### plantuml.jar kinds



### mermaid-cli kinds

agentflow, cynefin, eventmodeling, ishikawa, json, railroad, treeview, usecase, venn, wardley, zenuml

