//
//  steiner-algo.swift
//  ThesisCLI
//
//  Created by Le Anh on 23/1/26.
//
// ref: https://medium.com/@rkarthik3cse/steiner-tree-in-graph-explained-8eb363786599
import Foundation

// MARK: - Result Structure

/// Result of Steiner tree computation
public struct SteinerTreeResult {
    /// Nodes in the Steiner tree
    public let nodes: Set<String>
    
    /// Edges in the Steiner tree as (node1, node2, weight) tuples
    public let edges: [(String, String, Double)]
    
    /// Total cost/weight of the Steiner tree
    public let totalCost: Double
    
    public let timeConsumed: Double
    
    public init(nodes: Set<String>, edges: [(String, String, Double)], totalCost: Double, timeConsumed: Double = 0) {
        self.nodes = nodes
        self.edges = edges
        self.totalCost = totalCost
        self.timeConsumed = timeConsumed
    }
}

// MARK: - Min-Heap Priority Queue

private struct PriorityQueue {
    private var heap: [(node: String, dist: Double)] = []

    var isEmpty: Bool { heap.isEmpty }

    mutating func insert(_ node: String, priority: Double) {
        heap.append((node, priority))
        siftUp(heap.count - 1)
    }

    mutating func extractMin() -> (node: String, dist: Double)? {
        guard !heap.isEmpty else { return nil }
        if heap.count == 1 { return heap.removeLast() }
        let min = heap[0]
        heap[0] = heap.removeLast()
        siftDown(0)
        return min
    }

    private mutating func siftUp(_ index: Int) {
        var i = index
        while i > 0 {
            let parent = (i - 1) / 2
            if heap[i].dist < heap[parent].dist {
                heap.swapAt(i, parent)
                i = parent
            } else { break }
        }
    }

    private mutating func siftDown(_ index: Int) {
        var i = index
        let count = heap.count
        while true {
            let left = 2 * i + 1, right = 2 * i + 2
            var smallest = i
            if left < count && heap[left].dist < heap[smallest].dist { smallest = left }
            if right < count && heap[right].dist < heap[smallest].dist { smallest = right }
            if smallest == i { break }
            heap.swapAt(i, smallest)
            i = smallest
        }
    }
}

// MARK: - Dijkstra Result

private struct DijkstraResult {
    let dist: [String: Double]
    let parent: [String: String?]
}

// MARK: - Steiner Tree Finder

/// Finds Steiner tree covering terminal vertices in an undirected weighted graph
public class SteinerTreeFinder {
    private let graph: UndirectedWeightedGraph

    public init(graph: UndirectedWeightedGraph) {
        self.graph = graph
    }

    /// Find Steiner tree covering all terminal vertices
    public func findSteinerTree(terminals: [String]) -> SteinerTreeResult {
        guard !terminals.isEmpty else {
            return SteinerTreeResult(nodes: [], edges: [], totalCost: 0.0, timeConsumed: 0.0)
        }

        let validTerminals = terminals.filter { graph.hasNode($0) }
        guard !validTerminals.isEmpty else {
            return SteinerTreeResult(nodes: [], edges: [], totalCost: 0.0, timeConsumed: 0.0)
        }

        let startTime = DispatchTime.now()

        var T: Set<String> = []
        var coveredTerminals: Set<String> = []
        var treeEdges: Set<String> = []
        var totalCost: Double = 0.0

        // Step 1: Add first terminal vertex to T
        let firstTerminal = validTerminals[0]
        print("Terminal Vertex \"\(firstTerminal)\" is added to T")
        T.insert(firstTerminal)
        coveredTerminals.insert(firstTerminal)

        // Step 2: While T does not span all terminals
        while coveredTerminals.count < validTerminals.count {
            // Run Dijkstra from every current vertex in T
            var dijkstraCache: [String: DijkstraResult] = [:]
            for vertexInT in T {
                dijkstraCache[vertexInT] = dijkstra(source: vertexInT)
            }

            // Step 2a: Select terminal x not in T closest to any vertex in T.
            // Track both the closest terminal and the T vertex that achieves it.
            var nextTerminal: String? = nil
            var bestSource: String? = nil
            var bestDist = Double.infinity

            for terminal in validTerminals {
                guard !coveredTerminals.contains(terminal) else { continue }
                for (vertexInT, result) in dijkstraCache {
                    if let d = result.dist[terminal], d < bestDist {
                        bestDist = d
                        nextTerminal = terminal
                        bestSource = vertexInT
                    }
                }
            }

            guard let x = nextTerminal, let source = bestSource else { break }

            print("Next Terminal Vertex to be added to T is: \"\(x)\"")

            // Step 2b: Add to T the shortest path connecting x with T.
            // `source` is the T vertex with the shortest path to x.
            let result = dijkstraCache[source]!
            let path = findParentPath(parent: result.parent, from: source, to: x)

            var prev = source
            for node in path {
                let edgeKey = normalizeEdge(prev, node)
                if !treeEdges.contains(edgeKey) {
                    treeEdges.insert(edgeKey)
                    if let weight = graph.getWeight(node1: prev, node2: node) {
                        totalCost += weight
                    }
                }
                T.insert(node)
                if validTerminals.contains(node) {
                    coveredTerminals.insert(node)
                }
                prev = node
            }
        }

        // Build edges list from treeEdges set
        var edges: [(String, String, Double)] = []
        for edgeKey in treeEdges {
            let components = edgeKey.split(separator: "-")
            let node1 = String(components[0])
            let node2 = String(components[1])
            if let weight = graph.getWeight(node1: node1, node2: node2) {
                edges.append((node1, node2, weight))
            }
        }

        let endTime = DispatchTime.now()
        let nanoTime = endTime.uptimeNanoseconds - startTime.uptimeNanoseconds
        let timeConsumed = Double(nanoTime) / 1_000_000_000.0

        return SteinerTreeResult(nodes: T, edges: edges, totalCost: totalCost, timeConsumed: timeConsumed)
    }

    // MARK: - Helper Methods

    /// Dijkstra's shortest path using a min-heap priority queue — O((V+E) log V)
    private func dijkstra(source: String) -> DijkstraResult {
        var dist: [String: Double] = [:]
        var parent: [String: String?] = [:]
        var visited: Set<String> = []

        for node in graph.allNodes() {
            dist[node.id] = Double.infinity
            parent[node.id] = nil
        }

        dist[source] = 0.0

        var pq = PriorityQueue()
        pq.insert(source, priority: 0.0)

        while let (current, currentDist) = pq.extractMin() {
            if visited.contains(current) { continue }
            visited.insert(current)

            // Skip stale entries
            if currentDist > (dist[current] ?? Double.infinity) { continue }

            for neighbor in graph.getNeighbors(of: current) {
                guard !visited.contains(neighbor),
                      let edgeWeight = graph.getWeight(node1: current, node2: neighbor) else { continue }

                let newDist = currentDist + edgeWeight
                if newDist < (dist[neighbor] ?? Double.infinity) {
                    dist[neighbor] = newDist
                    parent[neighbor] = current
                    pq.insert(neighbor, priority: newDist)
                }
            }
        }

        return DijkstraResult(dist: dist, parent: parent)
    }

    /// Find path from source to target using parent dictionary (excluding source, including target)
    private func findParentPath(parent: [String: String?], from: String, to: String) -> [String] {
        var path: [String] = []
        var current: String? = to

        while let node = current, node != from {
            path.insert(node, at: 0)
            current = parent[node] ?? nil
        }

        return path
    }

    /// Normalize edge key (node1 < node2 lexicographically)
    private func normalizeEdge(_ node1: String, _ node2: String) -> String {
        return node1 < node2 ? "\(node1)-\(node2)" : "\(node2)-\(node1)"
    }
}
