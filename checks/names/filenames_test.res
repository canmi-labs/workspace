open Testing

describe("file and directory names", () => {
  test("passes a router's parameter and group directories, their names held to the shape", () => {
    [
      "[step]",
      "[[lang]]",
      "[...rest]",
      "(app)",
      "[sign-in]",
      "[mark=mark]",
      "[key].txt",
    ]->Array.forEach(segment => expect(Filenames.fits(segment, ~file=false))->toBe(true))
  })

  test("refuses a bracketed name off the shape, and brackets on a file", () => {
    [
      "[Step]",
      "[step_one]",
      "[]",
      "(App)",
      "[step",
      "[mark=Mark]",
      "[key].TXT",
      "[a=]",
    ]->Array.forEach(segment => expect(Filenames.fits(segment, ~file=false))->toBe(false))
    expect(Filenames.fits("[step].ts", ~file=true))->toBe(false)
  })
})
