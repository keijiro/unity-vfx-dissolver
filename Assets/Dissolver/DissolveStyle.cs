namespace Dissolver {

// Ways to take the body apart. The camera, the timing, and the shading are the same for all
// of them.
public enum DissolveStyle
{
    // The surface peels off in long strips.
    Ribbons,

    // Layers of folded paper take wing.
    Flock,

    // The solid body crumbles into cubes.
    Blocks,

    // Square rods, which run through the body from front to back, get drawn out.
    Rods,

    // The body falls apart into horizontal cross sections.
    Slices
}

} // namespace Dissolver
