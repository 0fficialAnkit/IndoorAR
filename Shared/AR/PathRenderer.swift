//
//  PathRenderer.swift
//  Shared
//

import RealityKit
import UIKit

/// Renders 3D path segments and graph edge lines in an AR scene.
class PathRenderer {

    private weak var arView: ARView?
    private var pathAnchors: [Entity] = []
    private var edgeAnchors: [Entity] = []
    
    init(arView: ARView) {
        self.arView = arView
    }

    private func getOrCreatePathRoot() -> AnchorEntity {
        if let existing = arView?.scene.anchors.first(where: { $0.name == "PathRoot" }) as? AnchorEntity {
            return existing
        }
        let root = AnchorEntity(world: .zero)
        root.name = "PathRoot"
        arView?.scene.addAnchor(root)
        return root
    }

    private func getOrCreateEdgeRoot() -> AnchorEntity {
        if let existing = arView?.scene.anchors.first(where: { $0.name == "EdgeRoot" }) as? AnchorEntity {
            return existing
        }
        let root = AnchorEntity(world: .zero)
        root.name = "EdgeRoot"
        arView?.scene.addAnchor(root)
        return root
    }

    // MARK: - Navigation Path (yellow)

    /// Draws a continuous path through the given authored-frame positions,
    /// optionally remapped into the live AR-frame via `correctionTransform`.
    func renderPath(
        positions: [SIMD3<Float>],
        color: UIColor = .systemYellow
    ) {
        clearPath()
        guard positions.count >= 2, arView != nil else { return }

        let root = getOrCreatePathRoot()

        for i in 0..<(positions.count - 1) {
            let anchor = createSegment(from: positions[i], to: positions[i + 1], color: color)
            anchor.children.first?.components.set(PathSegmentTag())
            root.addChild(anchor)
            pathAnchors.append(anchor)
        }
    }

    func clearPath() {
        if let root = arView?.scene.anchors.first(where: { $0.name == "PathRoot" }) as? AnchorEntity {
            root.children.removeAll()
        }
        pathAnchors.removeAll()
    }

    // MARK: - Graph Edges (green)

    /// Draws all edges in the graph as green lines, with each authored endpoint
    /// remapped through `correctionTransform`.
    func renderEdges(
        graph: CampusGraph,
        color: UIColor = .systemGreen
    ) {
        clearEdges()
        guard arView != nil else { return }

        let root = getOrCreateEdgeRoot()

        for edge in graph.edges {
            guard let from = graph.getWaypoint(byID: edge.fromID),
                  let to = graph.getWaypoint(byID: edge.toID) else { continue }

            let anchor = createSegment(
                from: from.simdPosition,
                to: to.simdPosition,
                color: color
            )
            anchor.children.first?.components.set(EdgeLineTag())
            root.addChild(anchor)
            edgeAnchors.append(anchor)
        }
    }

    func clearEdges() {
        if let root = arView?.scene.anchors.first(where: { $0.name == "EdgeRoot" }) as? AnchorEntity {
            root.children.removeAll()
        }
        edgeAnchors.removeAll()
    }
    
    func updateCorrection(_ correction: simd_float4x4) {
        if let pathRoot = arView?.scene.anchors.first(where: { $0.name == "PathRoot" }) as? AnchorEntity {
            pathRoot.transform.matrix = correction
        }
        if let edgeRoot = arView?.scene.anchors.first(where: { $0.name == "EdgeRoot" }) as? AnchorEntity {
            edgeRoot.transform.matrix = correction
        }
    }

    // MARK: - Clear All

    func clearAll() {
        clearPath()
        clearEdges()
    }

    // MARK: - Segment Creation

    private func createSegment(
        from start: SIMD3<Float>,
        to end: SIMD3<Float>,
        color: UIColor
    ) -> Entity {
        let midpoint = (start + end) / 2
        let direction = end - start
        let length = simd_length(direction)

        // A plain Entity (NOT an AnchorEntity) so its transform composes with the
        // path/edge root's correction transform. A nested AnchorEntity would be
        // independently world-anchored by RealityKit and ignore the root's
        // correction, drawing the segment offset from its waypoints.
        let segment = Entity()
        segment.position = midpoint

        let box = ModelEntity(
            mesh: .generateBox(width: 0.015, height: 0.005, depth: length),
            materials: [UnlitMaterial(color: color.withAlphaComponent(0.8))]
        )

        // Orient the box to point from start to end
        if length > 0.001 {
            let forward = normalize(direction)
            let up = SIMD3<Float>(0, 1, 0)
            let right = normalize(cross(up, forward))
            let correctedUp = cross(forward, right)
            let rotationMatrix = float3x3(columns: (right, correctedUp, forward))
            box.orientation = simd_quatf(rotationMatrix)
        }

        segment.addChild(box)
        return segment
    }
}
