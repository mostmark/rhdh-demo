package ${{values.java_package_name}};

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

/** An item. {@code id} is set by the server. */
public record Item(Long id, @NotBlank @Size(max = 100) String name, String description) {

    Item withId(long newId) {
        return new Item(newId, name, description);
    }
}
