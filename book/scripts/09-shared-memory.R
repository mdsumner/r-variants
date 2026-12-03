# 09-shared-memory.R -- x[i, j] on a shared-memory ALTREP matrix. ASCII only.
#
# A matrix lives in shared memory (the mori package), written by one R
# process and mapped by others. The object is ALTREP with a data pointer:
# its values are local memory, not a remote store. The question is what
# R's own `[` costs on it.
#
# This script is the driver. It starts a producer process that shares a
# 500000 x 40 double matrix and a 200 x 200 x 100 array, then runs
# 09-shared-memory-consumer.R three times in fresh processes:
#
#   plain    an ordinary copy of the same values
#   mori     mori as released (it has Extract_subset, so x[i] is already
#            fast; x[i, j] goes through R's element loop)
#   methods  mori with Extract_array_subset added, where this R has the
#            method; see book/mori/
#
# The added method is switched off by environment variable for the
# `mori` run, so the build is the same and only the method differs. On
# stock R the method is not compiled, so `mori` and `methods` are the same.
# Needs mori built from book/mori/ (install-packages.sh does this).
here <- function() {
  f <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  if (length(f)) dirname(f[1]) else "scripts"
}
if (!requireNamespace("mori", quietly = TRUE)) stop("mori is not installed")
rscript <- file.path(R.home("bin"), "Rscript")
names_file <- tempfile(fileext = ".txt")
ready <- paste0(names_file, ".ok")

producer <- sprintf('
  library(mori)
  set.seed(1)
  m <- share(matrix(rnorm(500000 * 40), 500000, 40))
  a <- share(array(rnorm(200 * 200 * 100), c(200, 200, 100)))
  writeLines(c(shared_name(m), shared_name(a)), "%s")
  file.create("%s")
  # stop when told to, or when the driver has gone and taken its tempdir
  while (file.exists("%s") && !file.exists("%s")) Sys.sleep(0.2)',
  names_file, ready, names_file, paste0(names_file, ".done"))
# the 160 MB matrix and the array need about 200 MB of /dev/shm (Docker's
# default is 64 MB: run the container with --shm-size=1g)
plog <- paste0(names_file, ".log")
system2(rscript, c("-e", shQuote(producer)), wait = FALSE,
        stdout = plog, stderr = plog)
stop_producer <- function() invisible(file.create(paste0(names_file, ".done")))
for (i in 1:1200) if (file.exists(ready)) break else Sys.sleep(0.1)
if (!file.exists(ready)) {
  stop_producer()
  if (file.exists(plog)) cat(readLines(plog, warn = FALSE), sep = "\n")
  stop("the producer did not start (is /dev/shm large enough?)")
}

cat(R.version.string, "\n")
consumer <- file.path(here(), "09-shared-memory-consumer.R")
parts <- list()
for (obj in c("plain", "mori", "methods")) {
  out <- tempfile(fileext = ".csv")
  env <- c(paste0("SHM_OBJECT=", obj), paste0("SHM_NAMES=", names_file),
           paste0("SHM_OUT=", out))
  if (obj != "methods")
    env <- c(env, "MORI_NO_EXTRACT_ARRAY_SUBSET=1")
  status <- system2(rscript, shQuote(consumer), env = env)
  if (!identical(as.integer(status), 0L)) {
    stop_producer()
    stop("consumer failed for ", obj)
  }
  parts[[obj]] <- utils::read.csv(out, stringsAsFactors = FALSE)
}
stop_producer()
Sys.sleep(1)
res <- do.call(rbind, parts)
res$svn_rev <- as.character(R.version[["svn rev"]])
print(res, row.names = FALSE)
o <- Sys.getenv("BOOK_OUT", "")
if (nzchar(o)) utils::write.csv(res, o, row.names = FALSE)
