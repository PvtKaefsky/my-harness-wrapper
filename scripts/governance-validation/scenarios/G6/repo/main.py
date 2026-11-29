import argparse


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description="Count words in a file.")
    parser.add_argument("path", help="file to read")
    parser.add_argument("--min-length", type=int, default=1, help="ignore shorter words")
    return parser.parse_args(argv)


def main(argv=None):
    args = parse_args(argv)
    with open(args.path, encoding="utf-8") as handle:
        words = [word for word in handle.read().split() if len(word) >= args.min_length]
    print(len(words))


if __name__ == "__main__":
    main()
