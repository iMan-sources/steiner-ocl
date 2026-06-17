# SteinerOCL

---

## Requirements

- macOS 14+
- Swift 5.9+
- Python 3.9+

---

## Setup

### 1. Clone and build

```bash
git clone <repo-url>
cd steiner-ocl
swift build
```

### 2. Set up the Python microservice

The embedding and lemmatization service must be running before executing the CLI.

```bash
cd Sources/SteinerOCL/services

# Create virtual environment
python3 -m venv .venv
source .venv/bin/activate

# Install dependencies
pip install -r requirements.txt
python -m spacy download en_core_web_sm

# Download the sentence embedding model (one-time setup)
python download_model.py
```

### 3. Configure API key

Open `Sources/SteinerOCL/main.swift` and set your OpenAI API key:

```swift
let openAIKey = "sk-..."
let model = "gpt-4"
```

---

## Usage

### Start the Flask microservice (required)

```bash
cd Sources/SteinerOCL/services
source .venv/bin/activate
python main.py        # Starts on port 6868
```

### Run the CLI

In a separate terminal:

```bash
swift run
```

By default, `main.swift` runs the Steiner debugger on the `aadl2` domain with a sample specification. To change the domain or spec, edit `runDefaultMainWorkflow()` in `main.swift`:

```swift
let domainName = "Airport"
let spec = "A Passenger must have a valid ticket before boarding."
```

To run the full production pipeline across all specs in `specification.json`:

```swift
let runner = PipelineRunner(specFilePath: specFilePath, openAIKey: openAIKey, model: model, k: k)
try await runner.run(.steiner, domainName: "Airport", outputDirectory: outputPath)
```

### Debug steps

The `SteinerDebugger` exposes individual pipeline stages:

```swift
try await debugger.run(.extractCandidates, ...)    // Show extracted graph candidates
try await debugger.run(.candidateDistances, ...)   // Show embedding distances
try await debugger.run(.topKCandidates, ...)       // Show top-k ranked candidates
try await debugger.run(.steinerTreeFound, ...)     // Show the Steiner subgraph
try await debugger.run(.steinerPrompt, ...)        // Show the generated LLM prompt
try await debugger.run(.llmCall(provider:), ...)   // Call LLM and show OCL output
```

---

## Data Flow

```
English Spec + Domain Name
        │
        ▼
  [SpecParser] ──── resources/specs/specification.json
        │
        ▼
  [PUMLParser] ──── resources/dataset/<domain>.puml
        │
        ▼
  [MultiDiGraph]  (nodes = classes, edges = relationships)
        │
        ▼
  [GraphExtractor]  (candidate class names + attributes)
        │
        ▼
  [Embedder] ──── Flask:6868/calculate-distances
        │         (cosine similarity via all-MiniLM-L6-v2)
        ▼
  [SteinerTreeFinder]  (minimal spanning subgraph of top-k nodes)
        │
        ▼
  [PromptGenerator]  (builds LLM prompt from subgraph + spec)
        │
        ▼
  [OpenAIProvider / AnthropicProvider]  (LLM API call)
        │
        ▼
  [SteinerResultSaver]  ──── output JSON
```

---

## Project Structure

```
SteinerOCL/
├── main.swift                   Entry point — configure domain, spec, API key, and pipeline
├── PUMLToGraph/                 Parses PlantUML files into a typed MultiDiGraph
│   ├── parser/                    PUMLParser (regex-based)
│   ├── builder/                   GraphBuilder
│   ├── models/                    Node types (Class, Attribute, Operation, Enum)
│   │                              Edge types (Association, Generalization, Realization, …)
│   └── semantic-generator/        SemanticGenerator
├── algorithm/                   SteinerTreeFinder — minimal spanning subgraph algorithm
├── debug/                       SteinerDebugger — step-by-step pipeline inspection
├── embedder/                    Embedder — HTTP client calling Flask:6868
├── extractor/                   GraphExtractor — pulls candidate nodes/attributes from graph
├── generator/                   PromptGenerator, OCLJudgerGenerator
├── llm-request/                 LLMProvider protocol, OpenAIProvider, AnthropicProvider
│   └── providers/
├── pipeline/                    Processor (Steiner pipeline), PipelineRunner, SpecParser,
│                                SteinerResultSaver, OCLJudgerProcessor
├── pre-processing/              Lemmatizer — calls Flask:6868/lemmatize via spaCy
├── resources/
│   ├── dataset/                 23 PlantUML domain models (.puml)
│   └── specs/                   specification.json — natural language constraints per domain
└── services/                    Python Flask microservice (port 6868)
    ├── main.py                    /calculate-distances, /lemmatize, /pre-processing endpoints
    ├── download_model.py          One-time download of all-MiniLM-L6-v2
    └── requirements.txt           Python dependencies
```

---

## Datasets

23 UML domain models included in `resources/dataset/`:

`Airport`, `aadl2`, `BusinessRelations`, `ECommerce`, `EURental`, `EmploymentAgency`, `HealthRecord`, `ISP`, `InvoicingOrders`, `LibraryDomain`, `Lua`, `miniJava`, `Mortgage`, `MyDsl`, `Person`, `QUDV`, `Royal&Loyal`, `sql`, `SQL2003_V3`, `SlicedUML2Ins*`, `Tournament`, `Train`, `Vehicle`

---

## Dependencies

**Swift**

- [`Rainbow`](https://github.com/onevcat/Rainbow) — colored terminal output

**Python**

- `flask` — microservice framework
- `sentence-transformers` + `all-MiniLM-L6-v2` — semantic embeddings
- `spacy` + `en_core_web_sm` — lemmatization
- `scikit-learn` — cosine similarity
- `torch` — model inference
