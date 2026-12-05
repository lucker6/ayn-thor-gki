#!/usr/bin/env python3
"""Port the android15-6.6 zram driver (multi-comp / recompression) to android13-5.15.

Usage: port_zram.py <a66 dir with zram_drv.c ...> <kernel tree>
Every replacement must match exactly the expected number of times.
"""
import pathlib
import sys

src = pathlib.Path(sys.argv[1])
ksrc = pathlib.Path(sys.argv[2])
zdir = ksrc / "drivers/block/zram"


def sub(text, old, new, count=1):
    n = text.count(old)
    if n != count:
        sys.exit(f"ERROR: expected {count}x, found {n}x: {old[:70]!r}")
    return text.replace(old, new)


# zcomp.[ch], zram_drv.h and Kconfig are taken unchanged
for f in ("zcomp.c", "zcomp.h", "zram_drv.h", "Kconfig"):
    (zdir / f).write_text((src / f).read_text())

c = (src / "zram_drv.c").read_text()

# --- backing device (only built with CONFIG_ZRAM_WRITEBACK) ---
c = sub(c, "blkdev_put(bdev, zram);",
        "blkdev_put(bdev, FMODE_READ|FMODE_WRITE|FMODE_EXCL);", 2)
c = sub(c, """	bdev = blkdev_get_by_dev(inode->i_rdev, BLK_OPEN_READ | BLK_OPEN_WRITE,
				 zram, NULL);""",
        """	bdev = blkdev_get_by_dev(inode->i_rdev,
			FMODE_READ | FMODE_WRITE | FMODE_EXCL, zram);""")
c = sub(c, """	bio = bio_alloc(zram->bdev, 1, parent->bi_opf, GFP_NOIO);
""", """	bio = bio_alloc(GFP_NOIO, 1);
	bio_set_dev(bio, zram->bdev);
	bio->bi_opf = parent->bi_opf;
""")
c = sub(c, """		bio_init(&bio, zram->bdev, &bio_vec, 1,
			 REQ_OP_WRITE | REQ_SYNC);
""", """		bio_init(&bio, &bio_vec, 1);
		bio_set_dev(&bio, zram->bdev);
		bio.bi_opf = REQ_OP_WRITE | REQ_SYNC;
""")
c = sub(c, """	bio_init(&bio, zw->zram->bdev, &bv, 1, REQ_OP_READ);
""", """	bio_init(&bio, &bv, 1);
	bio_set_dev(&bio, zw->zram->bdev);
	bio.bi_opf = REQ_OP_READ;
""")

# --- zsmalloc of 5.15 returns 0 on failure (ERR_PTR-style values since v6.0) ---
c = sub(c, "	unsigned long handle = -ENOMEM;\n", "	unsigned long handle = 0;\n")
c = sub(c, "	if (IS_ERR_VALUE(handle))\n		handle = zs_malloc(",
        "	if (!handle)\n		handle = zs_malloc(")
c = sub(c, "	if (IS_ERR_VALUE(handle)) {\n		zcomp_stream_put(",
        "	if (!handle) {\n		zcomp_stream_put(")
c = sub(c, "		if (IS_ERR_VALUE(handle))\n			return PTR_ERR((void *)handle);",
        "		if (!handle)\n			return -ENOMEM;")
c = sub(c, "	if (IS_ERR_VALUE(handle_new)) {", "	if (!handle_new) {")
c = sub(c, "		return PTR_ERR((void *)handle_new);", "		return -ENOMEM;")
if "IS_ERR_VALUE" in c:
    sys.exit("ERROR: IS_ERR_VALUE left")

# --- block layer: open/openers/cleanup ---
c = sub(c, "disk_openers(disk)", "disk->part0->bd_openers")
c = sub(c, "disk_openers(zram->disk)", "zram->disk->part0->bd_openers")
c = sub(c, """static int zram_open(struct gendisk *disk, blk_mode_t mode)
{
	struct zram *zram = disk->private_data;
""", """static int zram_open(struct block_device *bdev, fmode_t mode)
{
	struct gendisk *disk = bdev->bd_disk;
	struct zram *zram = disk->private_data;
""")
c = sub(c, "	put_disk(zram->disk);\n", "	blk_cleanup_disk(zram->disk);\n", 2)
# 5.15 has no QUEUE_FLAG_SYNCHRONOUS; swap uses ->rw_page to set SWP_SYNCHRONOUS_IO
c = sub(c, "	blk_queue_flag_set(QUEUE_FLAG_SYNCHRONOUS, zram->disk->queue);\n",
        "	blk_queue_flag_clear(QUEUE_FLAG_ADD_RANDOM, zram->disk->queue);\n")
c = sub(c, "	blk_queue_max_discard_sectors(zram->disk->queue, UINT_MAX);\n",
        "	blk_queue_max_discard_sectors(zram->disk->queue, UINT_MAX);\n"
        "	blk_queue_flag_set(QUEUE_FLAG_DISCARD, zram->disk->queue);\n")
c = sub(c, "const struct class *class,", "struct class *class,", 2)
c = sub(c, "const struct class_attribute *attr,", "struct class_attribute *attr,", 2)

# --- ->rw_page (removed upstream in v6.4) ---
c = sub(c, """static void zram_submit_bio(struct bio *bio)
{""", """/*
 * android13-5.15 compat: ->rw_page was removed upstream in v6.4, but on 5.15
 * mm/swapfile.c sets SWP_SYNCHRONOUS_IO only for block devices providing it.
 * Without it zram swap-in would go through the swap cache and readahead.
 */
static int zram_rw_page(struct block_device *bdev, sector_t sector,
		       struct page *page, unsigned int op)
{
	struct zram *zram = bdev->bd_disk->private_data;
	u32 index = sector >> SECTORS_PER_PAGE_SHIFT;
	unsigned long start_time;
	int ret;

	if (PageTransHuge(page))
		return -ENOTSUPP;
	if (unlikely(sector & (SECTORS_PER_PAGE - 1)) ||
	    unlikely(index >= (zram->disksize >> PAGE_SHIFT)))
		return -EINVAL;

	start_time = disk_start_io_acct(bdev->bd_disk, SECTORS_PER_PAGE, op);
	if (op_is_write(op))
		ret = zram_write_page(zram, page, index);
	else
		ret = zram_read_page(zram, page, index, NULL);
	disk_end_io_acct(bdev->bd_disk, op, start_time);

	/*
	 * On error return without page_endio(): the caller (swap_readpage,
	 * __swap_writepage) then resubmits the I/O as a bio.
	 */
	if (unlikely(ret < 0)) {
		if (op_is_write(op))
			atomic64_inc(&zram->stats.failed_writes);
		else
			atomic64_inc(&zram->stats.failed_reads);
		return ret;
	}
	if (!op_is_write(op))
		flush_dcache_page(page);

	zram_slot_lock(zram, index);
	zram_accessed(zram, index);
	zram_slot_unlock(zram, index);

	page_endio(page, op_is_write(op), 0);
	return 0;
}

static void zram_submit_bio(struct bio *bio)
{""")
c = sub(c, """	.swap_slot_free_notify = zram_slot_free_notify,
	.owner = THIS_MODULE""", """	.swap_slot_free_notify = zram_slot_free_notify,
	.rw_page = zram_rw_page,
	.owner = THIS_MODULE""")

# 5.15 ->submit_bio returns blk_qc_t (void since v5.16); a mismatched type would also be a CFI
# violation at runtime
c = sub(c, "static void zram_submit_bio(struct bio *bio)\n{",
        "static blk_qc_t zram_submit_bio(struct bio *bio)\n{")
c = sub(c, """		WARN_ON_ONCE(1);
		bio_endio(bio);
	}
}
""", """		WARN_ON_ONCE(1);
		bio_endio(bio);
	}
	return BLK_QC_T_NONE;
}
""")

(zdir / "zram_drv.c").write_text(c)
print("zram ported")
