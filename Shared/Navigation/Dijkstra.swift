//
//  Dijkstra.swift
//  Shared
//

import Foundation

struct MinHeap<Element, Priority: Comparable> {
    private var elements: [(element: Element, priority: Priority)] = []
    
    var isEmpty: Bool { elements.isEmpty }
    
    mutating func insert(_ element: Element, priority: Priority) {
        elements.append((element, priority))
        var index = elements.count - 1
        while index > 0 {
            let parent = (index - 1) / 2
            if elements[index].priority >= elements[parent].priority { break }
            elements.swapAt(index, parent)
            index = parent
        }
    }
    
    mutating func popMin() -> Element? {
        guard !elements.isEmpty else { return nil }
        if elements.count == 1 { return elements.removeLast().element }
        
        let min = elements[0].element
        elements[0] = elements.removeLast()
        var index = 0
        while true {
            let left = index * 2 + 1
            let right = index * 2 + 2
            var smallest = index
            if left < elements.count, elements[left].priority < elements[smallest].priority {
                smallest = left
            }
            if right < elements.count, elements[right].priority < elements[smallest].priority {
                smallest = right
            }
            if smallest == index { break }
            elements.swapAt(index, smallest)
            index = smallest
        }
        return min
    }
}

enum Dijkstra {

    /// Returns the ordered list of waypoint IDs for the shortest path, or nil if unreachable.
    static func shortestPath(
        in graph: CampusGraph,
        from startID: UUID,
        to endID: UUID
    ) -> [UUID]? {
        guard graph.getWaypoint(byID: startID) != nil,
              graph.getWaypoint(byID: endID) != nil else { return nil }

        if startID == endID { return [startID] }

        var dist: [UUID: Double] = [startID: 0]
        var prev: [UUID: UUID] = [:]
        var pq = MinHeap<UUID, Double>()
        pq.insert(startID, priority: 0)

        while let current = pq.popMin() {
            if current == endID {
                return reconstructPath(prev: prev, from: startID, to: endID)
            }

            let currentDist = dist[current]!

            for (neighbor, edge) in graph.neighbors(of: current) {
                let alt = currentDist + edge.weight
                if alt < dist[neighbor.id, default: .infinity] {
                    dist[neighbor.id] = alt
                    prev[neighbor.id] = current
                    pq.insert(neighbor.id, priority: alt)
                }
            }
        }

        return nil // No path found
    }

    /// Computes shortest paths from a single source to all reachable nodes.
    static func shortestPaths(
        in graph: CampusGraph,
        from startID: UUID
    ) -> (dist: [UUID: Double], prev: [UUID: UUID]) {
        var dist: [UUID: Double] = [startID: 0]
        var prev: [UUID: UUID] = [:]
        var pq = MinHeap<UUID, Double>()
        pq.insert(startID, priority: 0)

        while let current = pq.popMin() {
            let currentDist = dist[current]!

            for (neighbor, edge) in graph.neighbors(of: current) {
                let alt = currentDist + edge.weight
                if alt < dist[neighbor.id, default: .infinity] {
                    dist[neighbor.id] = alt
                    prev[neighbor.id] = current
                    pq.insert(neighbor.id, priority: alt)
                }
            }
        }
        return (dist, prev)
    }

    /// Returns the total distance of a path through the given waypoint IDs.
    static func pathDistance(in graph: CampusGraph, path: [UUID]) -> Double {
        guard path.count >= 2 else { return 0 }
        var total: Double = 0
        for i in 0..<(path.count - 1) {
            guard let a = graph.getWaypoint(byID: path[i]),
                  let b = graph.getWaypoint(byID: path[i + 1]) else { continue }
            total += a.distance(to: b)
        }
        return total
    }

    static func reconstructPath(prev: [UUID: UUID], from start: UUID, to end: UUID) -> [UUID]? {
        var path: [UUID] = [end]
        var current = end
        while current != start {
            guard let previous = prev[current] else { return nil }
            path.append(previous)
            current = previous
        }
        return path.reversed()
    }
}
