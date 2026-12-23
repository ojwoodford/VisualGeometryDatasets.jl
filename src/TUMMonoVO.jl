# The TUM monoVO dataset, from the paper "A Photometrically Calibrated Benchmark For
# Monocular Visual Odometry" (Engel, Usenko & Cremers, 2016): https://arxiv.org/abs/1607.02555
# https://cvg.cit.tum.de/data/datasets/mono-dataset
import p7zip_jll, DelimitedFiles.readdlm
export loadtummonovo, TUMMonoVOSequence

const tummonovourl = "https://vision.in.tum.de/mono/dataset/"

# Sequence => sha256, for those recorded so far
const tummonovosha256 = Dict(
    14 => "5d71e01095f8509a7dabb451edba54171b546ac3d49790107e91decb758cdf5b",
)

struct TUMMonoVOSequence{T<:AbstractFloat}
    name::String
    images::Vector{String}      # Frame file paths, in order (8-bit grayscale, distorted)
    times::Vector{Float64}      # Frame timestamps (seconds)
    exposures::Vector{T}        # Frame exposure times (milliseconds)
    imsize::SVector{2, Int}     # Image width and height (pixels)
    K::SMatrix{3, 3, T, 9}      # Calibration matrix, with (0, 0) the center of the top left pixel
    omega::T                    # FOV lens distortion parameter
    invresponse::Vector{T}      # Inverse camera response: invresponse[v+1] is the irradiance of pixel value v, in 0-255
    vignette::String            # File path of the vignette image (16-bit grayscale): attenuation factors, scaled by their maximum
    poses::Vector{Union{Nothing, SMatrix{3, 4, T, 12}}} # Ground truth [R t] per frame, mapping camera (or, for
                                                        # sequences 1-16, tracked body) to world coordinates
end

function Base.show(io::IO, x::TUMMonoVOSequence{T}) where T
    @printf(io, "TUMMonoVOSequence{%s} %s: %d frames, %d with ground truth poses\n", T, x.name, length(x.images), count(!isnothing, x.poses))
end

# Extract all the files in a zip archive to a folder
extractzip(fpath, dir) = run(pipeline(`$(p7zip_jll.p7zip()) x $fpath -o$dir -y`; stdout=devnull))

# Download and extract a sequence (once), returning the path to its folder
function tummonovopath(sequence::Int)
    name = @sprintf("sequence_%02d", sequence)
    root = joinpath(localpath(), "TUMMonoVO")
    outdir = joinpath(root, name)
    if !isdir(outdir)
        mkpath(root)
        fpath = joinpath(root, name * ".zip")
        download_verify(string(tummonovourl, name, ".zip"), get(tummonovosha256, sequence, nothing), fpath)
        tmpdir = mktempdir(root)
        try
            extractzip(fpath, tmpdir)
            rm(fpath)
            # The images are in their own archive, inside the sequence's one
            src = joinpath(tmpdir, name)
            extractzip(joinpath(src, "images.zip"), joinpath(src, "images"))
            rm(joinpath(src, "images.zip"))
            # Some archives have a stray temporary file
            foreach(rm, filter(f -> startswith(basename(f), ".fuse_hidden"), readdir(src; join=true)))
            mv(src, outdir)
        finally
            rm(tmpdir; recursive=true, force=true)
        end
    end
    return outdir
end

# Convert a (tx, ty, tz, qx, qy, qz, qw) pose to a 3x4 [R t] matrix, optionally inverting the rotation
function quatpose(v, invertrotation::Bool, T::Type)
    any(isnan, v) && return nothing
    x, y, z, w = SVector{4, Float64}(v[4], v[5], v[6], v[7]) / sqrt(v[4]^2 + v[5]^2 + v[6]^2 + v[7]^2)
    invertrotation && (w = -w)
    return SMatrix{3, 4, T, 12}(1-2*(y*y+z*z), 2*(x*y+z*w), 2*(x*z-y*w),
                                2*(x*y-z*w), 1-2*(x*x+z*z), 2*(y*z+x*w),
                                2*(x*z+y*w), 2*(y*z-x*w), 1-2*(x*x+y*y),
                                v[1], v[2], v[3])
end

function readtummonovo(dir::String, invertrotation::Bool, T::Type)
    images = filter(endswith(".jpg"), readdir(joinpath(dir, "images"); join=true))

    # Geometric calibration: focal lengths and principal point relative to the image size, and distortion
    lines = readlines(joinpath(dir, "camera.txt"))
    fx, fy, cx, cy, omega = parse.(Float64, split(lines[1]))
    w, h = parse.(Int, split(lines[2]))
    K = SMatrix{3, 3, T, 9}(fx*w, 0, 0, 0, fy*h, 0, cx*w-0.5, cy*h-0.5, 1)

    # Photometric calibration
    invresponse = parse.(T, split(readline(joinpath(dir, "pcalib.txt"))))

    # Per frame data
    times = readdlm(joinpath(dir, "times.txt"), Float64)
    poses = readdlm(joinpath(dir, "groundtruthSync.txt"), Float64)
    length(images) == size(times, 1) == size(poses, 1) || error("inconsistent number of frames in " * dir)

    return TUMMonoVOSequence{T}(basename(dir), images, times[:,2], times[:,3], SVector(w, h), K, omega, invresponse,
                                joinpath(dir, "vignette.png"), [quatpose(p, invertrotation, T) for p in eachrow(poses[:,2:end])])
end

"""
    loadtummonovo(sequence, T=Float64)

Load a sequence (1 to 50) of the TUM monoVO dataset, for evaluating monocular visual
odometry. The first call for a sequence downloads and extracts it (0.2 to 2.5 GB).

Returns a `TUMMonoVOSequence`, containing:
  - `images`: image file paths, one per frame.
  - `times` and `exposures`: per frame timestamps (s) and exposure times (ms).
  - `imsize`, `K` and `omega`: the image size and geometric calibration. The normalized
    (undistorted) image point `p`, with `r = norm(p)`, projects to the pixel
    `K * [p * atan(2 * r * tan(omega / 2)) / (r * omega); 1]`, where (0, 0) is the center
    of the top left pixel, so add 1 for Julia array indices.
  - `invresponse` and `vignette`: the photometric calibration. The irradiance of a pixel of
    value `v` is `invresponse[v+1] / V`, where `V` is the value of the vignette image at
    that pixel, divided by the image's maximum. Dividing by exposure time gives a value
    that is comparable across frames.
  - `poses`: ground truth camera to world transformations, `[R t]`. These are only available
    for segments at the start and end of each sequence, and are `nothing` for other
    frames. Align trajectories to them with a similarity transformation. For sequences 1 to
    16, the poses are those of a tracked body, whose orientation differs from the camera's
    by a fixed rotation that the dataset does not provide, so only compare positions, as the
    official evaluation code does.
"""
function loadtummonovo(sequence::Int, T::Type=Float64)
    sequence in 1:50 || throw(DomainError(sequence, "sequence must be in the range 1 to 50"))
    # The files for sequences 1 to 16 store world to body rotations, but body to world translations. This was
    # found by comparing them to the DSO trajectories that come with the official evaluation code.
    return readtummonovo(tummonovopath(sequence), sequence <= 16, T)
end
