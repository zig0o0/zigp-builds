# beta001

`beta001` is a Python project leveraging OpenCV to process images and identify the position of a sliding piece within a background image.

## Features

- **Whitespace Removal:** Automatically crops the image to remove unnecessary whitespace.
- **Edge Detection:** Highlights the edges of images to improve the accuracy of template matching.
- **Slide Positioning:** Finds and marks the position of the sliding piece within the background image.

## Installation

1. Enter the project directory:
   ```sh
   cd beta001
   ```
2. Create and activate a virtual environment:
   ```sh
   python -m venv .venv
   .venv\Scripts\activate
   ```
3. Install the required dependencies:
   ```sh
   pip install -r requirements.txt
   ```

## Usage

The primary class in this project is `Beta001`. Here is how you can use it:

1. **Initialization:** Create an instance of `Beta001` by providing the paths to the gap image, background image, and output image path.
2. **Discern:** Call the `discern` method to process the images and find the position of the slide.

### Example

```python
from main import Beta001

if __name__ == "__main__":
    beta001 = Beta001(
        gap_image_path="demo/geetest4/1_slice.png",
        bg_image_path="demo/geetest4/1_bg.png",
        output_image_path="demo/geetest4/1_result.png",
    )
    position = beta001.discern()
    print(f"The position of the slide is: {position}")
```

**Input Images**:
- Background Image
> ![Background Image](demo/geetest4/1_bg.png)
- Slide Image
> ![Slide Image](demo/geetest4/1_slice.png)

**Output Image**:
> ![Result Image](demo/geetest4/1_result.png)

In the resulting image, the detected position of the sliding piece is highlighted with a red rectangle.

### Methods

- `remove_whitespace(image)`: Removes whitespace from an image.
- `apply_edge_detection(img)`: Applies edge detection on the given image.
- `find_position_of_slide(slide_pic, background_pic)`: Finds the position of the slide on the background picture.
- `discern()`: Performs the full discernment process to find the position of the slide in the given images.

## License

This project is licensed under the MIT License. See the [LICENSE](LICENSE) file for more details.

## Acknowledgements

- [OpenCV](https://opencv.org/) for their image processing library.