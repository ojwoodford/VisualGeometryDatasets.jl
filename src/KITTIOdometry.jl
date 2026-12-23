# The KITTI visual odometry / SLAM benchmark, from the paper "Are we ready for Autonomous
# Driving? The KITTI Vision Benchmark Suite" (Geiger, Lenz & Urtasun, 2012):
# https://www.cvlibs.net/datasets/kitti/eval_odometry.php
import DelimitedFiles.readdlm, Downloads, Zlib_jll
export loadkittiodometry, KITTIOdometrySequence

const kittiurl = "https://s3.eu-central-1.amazonaws.com/avg-kitti/"

# Archive => (file name, sha256)
const kittiarchives = Dict(
    :calib => ("data_odometry_calib.zip", "fa45d2bbff828776e6df689b161415fb7cd719345454b6d3567c2ff81fa4d075"),
    :poses => ("data_odometry_poses.zip", "a969190799bb3fc4a15f5f0675b1ee6b7067292599b3269bdafc1e5ba883b9e1"),
)

# The images for all sequences are in one large zip archive (23 GB for gray, 69 GB for color). However, the
# files are uncompressed, and those of each sequence are contiguous, so a sequence can be downloaded alone.
# Images => (byte offset, number of bytes) of each sequence in the archive data_odometry_<images>.zip
const kittiimageranges = Dict(
    :gray => [
        (20188078301, 2396918765), (6474789506, 535191451), (12887286225, 2618327679), (10351287333, 454800477), (20046315877, 141762424),
        (8888378495, 1462908838), (10806087810, 580629953), (22584997066, 571168307), (76, 2181293350), (17922268310, 845991556),
        (17273333490, 648934820), (8417077036, 471301459), (11386717763, 555901096), (15505613904, 1767719586), (3117718604, 336308417),
        (18768259866, 1023755283), (2181293426, 936425178), (19792015149, 254300728), (11942618859, 944667366), (3454027021, 2653467946),
        (6107494967, 367294539), (7009980957, 1407096079),
    ],
    :color => [
        (60179334296, 7104924796), (19398088005, 1591106514), (38391590066, 7778252140), (30813436131, 1364484087), (59763654394, 415679902),
        (26488557396, 4324878735), (32177920218, 1725260402), (67284259092, 1694499025), (76, 6533540571), (53437852848, 2527119085),
        (51527086185, 1910766663), (25096677639, 1391879757), (33903180620, 1668118166), (46169842206, 5357243979), (9333650427, 1018857913),
        (55964971933, 3043126176), (6533540647, 2800109780), (59008098109, 755556285), (35571298786, 2820291280), (10352508340, 7917872723),
        (18270381063, 1127706942), (20989194519, 4107483120),
    ],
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

# Extract the images from a run of uncompressed zip archive entries, to dir/image_<camera>/<frame>.png
function extractkittiimages(fpath::String, dir::String)
    open(fpath, "r") do fh
        while !eof(fh)
            # Read the entry's header
            header = read(fh, 30)
            field(T, offset) = Int(ltoh(only(reinterpret(T, header[offset+1:offset+sizeof(T)]))))
            valid = length(header) == 30 && field(UInt32, 0) == 0x04034b50 && field(UInt16, 6) == 0 && field(UInt16, 8) == 0
            valid || error("unexpected data in the KITTI image archive")
            name = String(read(fh, field(UInt16, 26)))
            skip(fh, field(UInt16, 28))

            # Read the data, and check it is intact
            data = read(fh, field(UInt32, 18))
            crc = ccall((:crc32, Zlib_jll.libz), Culong, (Culong, Ptr{UInt8}, Cuint), 0, data, length(data))
            crc == field(UInt32, 14) || error("corrupt file in the KITTI image archive: " * name)
            m = match(r"/(image_\d)/(\d{6}\.png)$", name)
            isnothing(m) && continue
            mkpath(joinpath(dir, m[1]))
            write(joinpath(dir, m[1], m[2]), data)
        end
    end
end

# Download and extract the images of a sequence (once), returning the path to its folder
function kittiimagepath(images::Symbol, sequence::Int)
    root = joinpath(localpath(), "KITTIOdometry", string(images))
    outdir = joinpath(root, @sprintf("%02d", sequence))
    if !isdir(outdir)
        mkpath(root)
        offset, len = kittiimageranges[images][sequence+1]
        tmpdir = mktempdir(root)
        try
            fpath = joinpath(tmpdir, "sequence.zip")
            Downloads.download("$(kittiurl)data_odometry_$images.zip", fpath; headers=["Range" => "bytes=$offset-$(offset+len-1)"])
            filesize(fpath) == len || error("unexpected download size for KITTI sequence $sequence")
            extractkittiimages(fpath, joinpath(tmpdir, "images"))
            mv(joinpath(tmpdir, "images"), outdir)
        finally
            rm(tmpdir; recursive=true, force=true)
        end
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
`:none`. The first call for a sequence downloads its images: 0.1 to 2.7 GB for `:gray`, and
0.4 to 7.9 GB for `:color`. With `:none`, only the calibration, timestamps and poses (2 MB)
are downloaded, and the projection matrices are those of the grayscale cameras.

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
        files = filter(endswith(".png"), readdir(joinpath(kittiimagepath(images, sequence), "image_$c"); join=true))
        length(files) == length(times) || error("inconsistent number of images for sequence " * name)
        return files
    end
    return KITTIOdometrySequence{T}(name, left, right, times, calib["P$(cameras[1]):"], calib["P$(cameras[2]):"], calib["Tr:"], poses)
end
