package ${{values.java_package_name}};

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

import org.junit.jupiter.api.Test;
import org.springframework.web.server.ResponseStatusException;

class ItemControllerTest {

	private final ItemController controller = new ItemController();

	@Test
	void createAndRead() {
		Item created = controller.create(new Item(null, "Pen", null)).getBody();
		assertEquals("Pen", controller.get(created.id()).name());
	}

	@Test
	void unknownItem() {
		assertThrows(ResponseStatusException.class, () -> controller.get(999_999));
	}

	@Test
	void seededItems() {
		assertEquals(2, controller.list().size());
	}
}
