require "csv"

namespace :books do
  # Creates books from a CSV with columns: title, category, pdf_url
  # (optional: description, reading_month, day_of_month, image_url).
  #
  # Idempotent: a row whose title already exists is skipped, never updated.
  # Categories must already exist; unknown ones abort the run before any write.
  #
  #   bin/rails books:import CSV=db/imports/2026-11-new-books.csv            # dry run (default)
  #   bin/rails books:import CSV=db/imports/2026-11-new-books.csv APPLY=1    # write
  desc "Create books from a CSV (dry run unless APPLY=1)"
  task import: :environment do
    path  = ENV.fetch("CSV") { abort "Set CSV=path/to/file.csv" }
    apply = ENV["APPLY"] == "1"
    rows  = CSV.read(path, headers: true, encoding: "bom|utf-8").map(&:to_h)

    categories = Category.all.index_by(&:name)
    missing = rows.map { |r| r["category"] }.uniq - categories.keys
    abort "Unknown categories: #{missing.join(', ')}" if missing.any?

    bad = rows.reject { |r| r["title"].present? && r["pdf_url"].to_s.start_with?("https://") }
    abort "Rows missing title or https pdf_url: #{bad.map { |r| r['title'] }.inspect}" if bad.any?

    existing = Book.pluck(:title).to_set
    to_create, skipped = rows.partition { |r| !existing.include?(r["title"]) }

    puts "#{apply ? 'APPLY' : 'DRY RUN'}: #{to_create.size} to create, #{skipped.size} already exist"
    skipped.each { |r| puts "  skip    #{r['title']}" }

    Book.transaction do
      to_create.each do |r|
        attrs = r.slice("title", "pdf_url", "description", "reading_month", "day_of_month", "image_url").compact_blank
        book = Book.new(attrs.merge(category: categories.fetch(r["category"])))
        book.validate!
        book.save! if apply
        puts "  #{apply ? 'created' : 'create '} [#{r['category']}] #{r['title']}"
      end
    end

    puts "Done. Re-run with APPLY=1 to write." unless apply
  end
end
