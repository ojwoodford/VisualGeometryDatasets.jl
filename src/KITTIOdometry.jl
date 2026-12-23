# The KITTI visual odometry / SLAM benchmark, from the paper "Are we ready for Autonomous
# Driving? The KITTI Vision Benchmark Suite" (Geiger, Lenz & Urtasun, 2012):
# https://www.cvlibs.net/datasets/kitti/eval_odometry.php
import DelimitedFiles.readdlm
export loadkittiodometry, KITTIOdometrySequence

const kittiurl = "https://s3.eu-central-1.amazonaws.com/avg-kitti/"

# Archive => (file name, sha256 (nothing if not yet recorded))
const kittiarchives = Dict(
    :calib => ("data_odometry_calib.zip", "fa45d2bbff828776e6df689b161415fb7cd719345454b6d3567c2ff81fa4d075"),
    :poses => ("data_odometry_poses.zip", "a969190799bb3fc4a15f5f0675b1ee6b7067292599b3269bdafc1e5ba883b9e1"),
    :gray => ("data_odometry_gray.zip", nothing),
    :color => ("data_odometry_color.zip", nothing),
)

struct KITTIOdometrySequence{T<:AbstractFloat}
    name::String
    left::Vector{String}                # Left image file paths, in order (empty if images=:none)
    right::Vector{String}               # Right image file paths
    times::Vector{Float64}              # Frame timestamps (seconds)
    Pleft::SMatrix{3, 4, T, 12}         # Projection matrices of the left and right images, from the coordinates of
    Pright::SMatrix{3, 4, T, 12}        # camera 0 (left grayscale), with (0, 0) the center of the top left pixel
    Tvelo::SMatrix{3, 4, T, 12}         # [R t] mapping velodyne coordinates to those of camera 0
    poses::Union{Nothing, Vector{SMatrix{3, 4, T, 12}}} # Ground truth [R t] per frame, mapping the coordinates
end                                                     # of camera 0 to those of camera 0 in the first frame

function Base.show(io::IO, x::KITTIOdometrySequence{T}) where T
    @printf(io, "KITTIOdometrySequence{%s} %s: %d frames, images %s, ground truth %s\n", T, x.name, length(x.times),
            isempty(x.left) ? "not loaded" : "available", isnothing(x.poses) ? "unavailable" : "available")
end

# Download and extract an archive (once), returning the path to its data
function kittipath(archive::Symbol)
    fname, sha256 = kittiarchives[archive]
    root = joinpath(localpath(), "KITTIOdometry")
    outdir = joinpath(root, string(archive))
    if !isdir(outdir)
        mkpath(root)
        fpath = joinpath(root, fname)
        download_verify(kittiurl * fname, sha256, fpath)
        tmpdir = mktempdir(root)
        try
            extractzip(fpath, tmpdir)
            mv(joinpath(tmpdir, "dataset"), outdir)
        finally
            rm(tmpdir; recursive=true, force=true)
        end
        rm(fpath)
    end
    return outdir
end

# Convert 12 values, in row-major order, to a 3x4 matrix
rowmajor34(v, T::Type) = SMatrix{3, 4, T, 12}(permutedims(reshape(collect(v), 4, 3)))

"""
    loadkittiodometry(sequence, T=Float64; images=:gray)

Load a sequence (0 to 21) of the KITTI odometry benchmark: rectified stereo images from a
car. Ground truth poses are only available for sequences 0 to 10.

`images` selects the images: `:gray` (cameras 0 and 1), `:color` (cameras 2 and 3) or
`:none`. Images for all sequences come in one archive, which the first call downloads and
extracts: 23 GB for `:gray` and 69 GB for `:color`, with twice that disk space needed
during extraction. With `:none`, only the calibration, timestamps and poses (2 MB) are
downloaded, and the projection matrices are those of the grayscale cameras.

Returns a `KITTIOdometrySequence`, containing:
  - `left` and `right`: image file paths, one per frame.
  - `times`: per frame timestamps (s).
  - `Pleft` and `Pright`: projection matrices, mapping points in the coordinates of
    camera 0 (left grayscale) to pixels, where (0, 0) is the center of the top left pixel, so
    add 1 for Julia array indices.
  - `Tvelo`: the transformation `[R t]` from velodyne to camera 0 coordinates.
  - `poses`: ground truth transformations `[R t]` from the coordinates of camera 0 in each
    frame to those in the first frame, in meters, or `nothing` if unavailable.
"""
function loadkittiodometry(sequence::Int, T::Type=Float64; images::Symbol=:gray)
    sequence in 0:21 || throw(DomainError(sequence, "sequence must be in the range 0 to 21"))
    images in (:gray, :color, :none) || throw(DomainError(images, "images must be :gray, :color or :none"))
    name = @sprintf("%02d", sequence)

    # Calibration and timestamps. Each calibration line is a name, then a 3x4 matrix.
    dir = joinpath(kittipath(:calib), "sequences", name)
    calib = Dict(l[1] => rowmajor34(parse.(Float64, l[2:end]), T) for l in split.(eachline(joinpath(dir, "calib.txt"))))
    times = vec(readdlm(joinpath(dir, "times.txt"), Float64))

    # Ground truth
    poses = nothing
    if sequence <= 10
        poses = [rowmajor34(p, T) for p in eachrow(readdlm(joinpath(kittipath(:poses), "poses", name * ".txt"), Float64))]
        length(poses) == length(times) || error("inconsistent number of poses for sequence " * name)
    end

    # Images
    cameras = images == :color ? (2, 3) : (0, 1)
    left, right = map(cameras) do c
        images == :none && return String[]
        files = filter(endswith(".png"), readdir(joinpath(kittipath(images), "sequences", name, "image_$c"); join=true))
        length(files) == length(times) || error("inconsistent number of images for sequence " * name)
        return files
    end
    return KITTIOdometrySequence{T}(name, left, right, times, calib["P$(cameras[1]):"], calib["P$(cameras[2]):"], calib["Tr:"], poses)
end
