<?php
/**
 * "Save" admin controller for {Vendor}\{Module} entity {Entity}.
 * Target: {Vendor}/{Module}/Controller/Adminhtml/{Entity}/Save.php
 *
 * A standard UI form posts FLAT field data — getPostValue() returns [{entity}_id, ...fields].
 * Do NOT unwrap a data/general key. Only EDITABLE_FIELDS reach the entity. On failure the
 * input is stashed in the data persistor, under the key the form DataProvider reads, so the form
 * repopulates.
 */
declare(strict_types=1);

namespace {Vendor}\{Module}\Controller\Adminhtml\{Entity};

use Magento\Backend\App\Action;
use Magento\Backend\App\Action\Context;
use Magento\Framework\App\Action\HttpPostActionInterface;
use Magento\Framework\App\Request\DataPersistorInterface;
use Magento\Framework\Controller\Result\Redirect;
use Magento\Framework\Data\Form\FormKey\Validator as FormKeyValidator;
use Magento\Framework\Exception\LocalizedException;
use Magento\Framework\Exception\NoSuchEntityException;
use {Vendor}\{Module}\Api\{Entity}RepositoryInterface;
use {Vendor}\{Module}\Model\{Entity}Factory;

/**
 * Admin {Entity} save controller.
 */
class Save extends Action implements HttpPostActionInterface
{
    public const ADMIN_RESOURCE = '{Vendor}_{Module}::{entity}';

    /**
     * Fields that the form may write. Any other posted key is ignored.
     */
    private const EDITABLE_FIELDS = ['title', 'is_active', 'content'];

    /**
     * @param \Magento\Backend\App\Action\Context $context
     * @param \Magento\Framework\Data\Form\FormKey\Validator $formKeyValidator
     * @param \{Vendor}\{Module}\Api\{Entity}RepositoryInterface $repository
     * @param \{Vendor}\{Module}\Model\{Entity}Factory $entityFactory
     * @param \Magento\Framework\App\Request\DataPersistorInterface $dataPersistor
     */
    public function __construct(
        Context $context,
        private readonly FormKeyValidator $formKeyValidator,
        private readonly {Entity}RepositoryInterface $repository,
        private readonly {Entity}Factory $entityFactory,
        private readonly DataPersistorInterface $dataPersistor,
    ) {
        parent::__construct($context);
    }

    /**
     * Persist the submitted form data.
     *
     * A posted id only selects the record to load, so the save updates it instead of inserting a
     * duplicate. Columns that the form does not have keep their values.
     * "Save and Continue Edit" posts a `back` parameter and returns to the saved record.
     *
     * @return \Magento\Framework\Controller\Result\Redirect
     */
    public function execute(): Redirect
    {
        $redirect = $this->resultRedirectFactory->create();

        if (!$this->formKeyValidator->validate($this->getRequest())) {
            $this->messageManager->addErrorMessage(__('Invalid form key. Please try again.'));
            return $redirect->setPath('*/*/');
        }

        $data = $this->getRequest()->getPostValue();
        if (!$data) {
            return $redirect->setPath('*/*/');
        }

        $id = (int) ($data['{entity}_id'] ?? 0);
        $data['{entity}_id'] = $id ?: null;

        try {
            /** @var \{Vendor}\{Module}\Model\{Entity} $entity */
            $entity = $id ? $this->repository->getById($id) : $this->entityFactory->create();
            $entity->addData(array_intersect_key($data, array_flip(self::EDITABLE_FIELDS)));
            $this->repository->save($entity);

            $this->messageManager->addSuccessMessage(__('You saved the {Entity}.'));
            $this->dataPersistor->clear('{vendor_lower}_{module_lower}_{entity}');

            if ($this->getRequest()->getParam('back')) {
                return $redirect->setPath('*/*/edit', ['{entity}_id' => $entity->getId(), '_current' => true]);
            }

            return $redirect->setPath('*/*/');
        } catch (NoSuchEntityException $e) {
            $this->messageManager->addErrorMessage(__('This {Entity} no longer exists.'));
            return $redirect->setPath('*/*/');
        } catch (LocalizedException $e) {
            $this->messageManager->addErrorMessage($e->getMessage());
        } catch (\Exception $e) {
            $this->messageManager->addExceptionMessage($e, __('Something went wrong while saving the {Entity}.'));
        }

        $this->dataPersistor->set('{vendor_lower}_{module_lower}_{entity}', $data);
        return $redirect->setPath('*/*/edit', ['{entity}_id' => $id ?: null, '_current' => true]);
    }
}
